namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Dict, Keyset, Math, Str, Vec};
use type Illuminate\Queue\{QueueManager, QueuePushable};
use type Illuminate\Queue\Events\{
    JobExceptionOccurred,
    JobFailed,
    JobProcessed,
    JobProcessing,
    Looping,
    WorkerStarting,
    WorkerStopping,
};
use type Illuminate\Queue\Jobs\InspectedJob;
use type Illuminate\Support\Collection;

// Filters a pushed job by its dispatch, queue and data, as Laravel's
// ($job, $queue, $data) callbacks do.
type QueueFakeFilter = (function(\Hacklar\QueueDispatch, string, mixed): bool);

// A filter, or the number of times the job should have been pushed.
case type QueueFakeCallback = QueueFakeFilter | int;

// An expected chained job: its name, or the command itself.
case type ExpectedQueueChainLink = string | \Hacklar\QueuedCommand;

// Runs before or after a job is pushed, with its dispatch, data and queue.
type QueueFakePushCallback = (function(
    \Hacklar\QueueDispatch,
    mixed,
    ?string,
): void);

// A raw payload pushed onto the fake.
type QueueFakeRawPush = shape(
    'payload' => string,
    'queue' => ?string,
    'options' => dict<string, mixed>,
);

// Filters a raw push by its payload, queue and options.
type QueueFakeRawFilter = (function(
    string,
    ?string,
    dict<string, mixed>,
): bool);

// A job the fake recorded, with the data it was pushed with.
type QueueFakeRecord = shape(
    'job' => \Hacklar\QueueDispatch,
    'data' => mixed,
    'createdAt' => int,
);

/**
 * Laravel's QueueFake. Laravel's fake extends the queue manager and
 * records the job objects pushed through it; the Hack manager is final
 * and jobs are named entries, so the fake intercepts the application's
 * JobQueue (every bus command, mail, notification and listener reaches
 * it) and records each job as its Hacklar\QueueDispatch: name, payload,
 * connection, queue, delay and chain. push(), later() and the rest record
 * a string job or a Hacklar\QueuedCommand the same way, and pass jobs the
 * fake does not fake on to the JobQueue. The manager methods forward to
 * the QueueManager it was given.
 *
 * Differences forced by Hack: jobs are matched by name (closures by
 * nameof CallQueuedClosure, or their "queue.closure.<name>" job name),
 * so assertPushed() takes no typed closure and no property array; a null
 * queue matches every queue, as a recorded job always has its resolved
 * queue; serializeAndRestore() round-trips a command through its JSON;
 * the closure-reflection helpers and __call are not ported.
 */
final class QueueFake implements Fake {
    use \Illuminate\Support\InteractsWithTime;
    use \Illuminate\Queue\Attributes\ReadsQueueAttributes;

    private QueueManager $manager;
    // The container the manager methods read configuration from.
    private ?\Illuminate\Container\Container $app = null;
    // The jobs the fake records, in order; delayed jobs are pushed too.
    private vec<QueueFakeRecord> $jobs = vec[];
    private vec<QueueFakeRecord> $delayed = vec[];
    private vec<QueueFakeRecord> $reserved = vec[];
    private vec<QueueFakeRawPush> $rawPushes = vec[];
    private bool $serializeAndRestore = false;
    private vec<QueueFakePushCallback> $beforePushingCallbacks = vec[];
    private vec<QueueFakePushCallback> $afterPushingCallbacks = vec[];

    /**
     * Create a new fake queue instance over the application's JobQueue.
     * $jobsToFake names the jobs to record (null records every job) and
     * $jobsToBeQueued the jobs to pass on; $manager is the manager the
     * manager methods forward to.
     */
    public function __construct(
        private \Hacklar\JobQueue $queue,
        private ?keyset<string> $jobsToFake = null,
        private keyset<string> $jobsToBeQueued = keyset[],
        ?QueueManager $manager = null,
    ) {
        $this->manager = $manager ?? new QueueManager();
        $queue->intercept((\Hacklar\QueueDispatch $job) ==> {
            $data = $job['payload'];
            $lane = $job['queue'];
            $this->runCallbacks(
                $this->beforePushingCallbacks,
                $job,
                $data,
                $lane,
            );
            if (!$this->shouldFakeJob($job['name'])) {
                $this->runCallbacks(
                    $this->afterPushingCallbacks,
                    $job,
                    $data,
                    $lane,
                );
                return null;
            }
            return () ==> {
                $this->record($job, $data);
                $this->runCallbacks(
                    $this->afterPushingCallbacks,
                    $job,
                    $data,
                    $lane,
                );
            };
        });
    }

    // Hack-only: lets the queue run jobs again, as when Laravel's
    // Queue::fakeFor() restores the manager.
    public function stopIntercepting(): void {
        $this->queue->stopIntercepting();
    }

    // Specify the jobs that should be queued instead of faked.
    public function except(vec<string> $jobsToBeQueued): this {
        $this->jobsToBeQueued =
            Keyset\union($this->jobsToBeQueued, $jobsToBeQueued);
        return $this;
    }

    // Assert if a job was pushed based on a truth-test callback, or pushed
    // the given number of times.
    public function assertPushed(
        string $job,
        ?QueueFakeCallback $callback = null,
    ): void {
        if ($callback is int) {
            $this->assertPushedTimes($job, $callback);
            return;
        }
        invariant(
            !C\is_empty($this->pushed($job, $callback)),
            '%s',
            'The expected ['.$job.'] job was not pushed.',
        );
    }

    // Assert if a job was pushed a number of times.
    public function assertPushedTimes(string $job, int $times = 1): void {
        $count = C\count($this->pushed($job));
        invariant(
            $count === $times,
            '%s',
            Str\format(
                'The expected [%s] job was pushed %d %s instead of %d %s.',
                $job,
                $count,
                $count === 1 ? 'time' : 'times',
                $times,
                $times === 1 ? 'time' : 'times',
            ),
        );
    }

    // Assert if a job was pushed exactly once.
    public function assertPushedOnce(string $job): void {
        $this->assertPushedTimes($job, 1);
    }

    // Assert if a job was pushed based on a truth-test callback.
    public function assertPushedOn(
        string $queue,
        string $job,
        ?QueueFakeFilter $callback = null,
    ): void {
        $this->assertPushed(
            $job,
            ($pushed, $pushedQueue, $data) ==> $pushedQueue === $queue &&
                ($callback is null || $callback($pushed, $pushedQueue, $data)),
        );
    }

    // Assert if a job was pushed with chained jobs based on a truth-test
    // callback.
    public function assertPushedWithChain(
        string $job,
        vec<ExpectedQueueChainLink> $expectedChain = vec[],
        ?QueueFakeFilter $callback = null,
    ): void {
        invariant(
            !C\is_empty($this->pushed($job, $callback)),
            '%s',
            'The expected ['.$job.'] job was not pushed.',
        );
        invariant(
            !C\is_empty($expectedChain),
            '%s',
            'The expected chain can not be empty.',
        );
        if ($this->isChainOfObjects($expectedChain))
            $this->assertPushedWithChainOfObjects(
                $job,
                Vec\map(
                    $expectedChain,
                    $link ==> ($link as \Hacklar\QueuedCommand)->entry,
                ),
                $callback,
            );
        else
            $this->assertPushedWithChainOfClasses(
                $job,
                Vec\map(
                    $expectedChain,
                    $link ==> $link is string ? $link : $link->entry['name'],
                ),
                $callback,
            );
    }

    // Assert if a job was pushed with an empty chain based on a truth-test
    // callback.
    public function assertPushedWithoutChain(
        string $job,
        ?QueueFakeFilter $callback = null,
    ): void {
        invariant(
            !C\is_empty($this->pushed($job, $callback)),
            '%s',
            'The expected ['.$job.'] job was not pushed.',
        );
        $this->assertPushedWithChainOfClasses($job, vec[], $callback);
    }

    // Assert if a job was pushed with chained jobs, comparing each chained
    // job's name and payload.
    protected function assertPushedWithChainOfObjects(
        string $job,
        vec<\Hacklar\QueueEntry> $expectedChain,
        ?QueueFakeFilter $callback,
    ): void {
        $expected = Vec\map(
            $expectedChain,
            $entry ==> tuple($entry['name'], $entry['payload']),
        );
        invariant(
            C\any(
                $this->pushed($job, $callback),
                $pushed ==> Vec\map(
                    $pushed['chain'] ?? vec[],
                    $entry ==> tuple($entry['name'], $entry['payload']),
                ) ===
                    $expected,
            ),
            '%s',
            'The expected chain was not pushed.',
        );
    }

    // Assert if a job was pushed with chained jobs, comparing the chained
    // job names where Laravel compares their classes.
    protected function assertPushedWithChainOfClasses(
        string $job,
        vec<string> $expectedChain,
        ?QueueFakeFilter $callback,
    ): void {
        invariant(
            C\any(
                $this->pushed($job, $callback),
                $pushed ==> Vec\map(
                    $pushed['chain'] ?? vec[],
                    $entry ==> $entry['name'],
                ) ===
                    $expectedChain,
            ),
            '%s',
            'The expected chain was not pushed.',
        );
    }

    // Assert if a closure was pushed based on a truth-test callback.
    public function assertClosurePushed(
        ?QueueFakeCallback $callback = null,
    ): void {
        $this->assertPushed(
            nameof \Illuminate\Queue\CallQueuedClosure,
            $callback,
        );
    }

    // Assert that a closure was not pushed based on a truth-test callback.
    public function assertClosureNotPushed(
        ?QueueFakeFilter $callback = null,
    ): void {
        $this->assertNotPushed(
            nameof \Illuminate\Queue\CallQueuedClosure,
            $callback,
        );
    }

    // Determine if the given chain is entirely composed of objects.
    protected function isChainOfObjects(
        vec<ExpectedQueueChainLink> $chain,
    ): bool {
        return !C\any($chain, $link ==> $link is string);
    }

    // Determine if a job was pushed based on a truth-test callback.
    public function assertNotPushed(
        string $job,
        ?QueueFakeFilter $callback = null,
    ): void {
        invariant(
            C\is_empty($this->pushed($job, $callback)),
            '%s',
            'The unexpected ['.$job.'] job was pushed.',
        );
    }

    // Assert the total count of jobs that were pushed.
    public function assertCount(int $expectedCount): void {
        $actualCount = C\count($this->jobs);
        invariant(
            $actualCount === $expectedCount,
            '%s',
            'Expected '.
            $expectedCount.
            ' jobs to be pushed, but found '.
            $actualCount.
            ' instead.',
        );
    }

    // Assert that no jobs were pushed.
    public function assertNothingPushed(): void {
        invariant(
            C\is_empty($this->jobs),
            '%s',
            "The following jobs were pushed unexpectedly:\n\n- ".
            Str\join(Vec\keys($this->pushedJobs()), "\n- ").
            "\n",
        );
    }

    // Get all of the jobs matching a truth-test callback.
    public function pushed(
        string $job,
        ?QueueFakeFilter $callback = null,
    ): vec<\Hacklar\QueueDispatch> {
        return $this->recordsFor($this->jobs, $job, $callback);
    }

    // Get all of the raw pushes matching a truth-test callback.
    public function pushedRaw(
        ?QueueFakeRawFilter $callback = null,
    ): vec<QueueFakeRawPush> {
        return $callback is null
            ? $this->rawPushes
            : Vec\filter(
                $this->rawPushes,
                $push ==> $callback(
                    $push['payload'],
                    $push['queue'],
                    $push['options'],
                ),
            );
    }

    // Get all of the queued listeners matching a truth-test callback: the
    // jobs queued for the listener, named "event.<listener>".
    public function listenersPushed(
        string $listenerClass,
        ?QueueFakeFilter $callback = null,
    ): vec<\Hacklar\QueueDispatch> {
        return $this->pushed('event.'.$listenerClass, $callback);
    }

    // Determine if there are any stored jobs for a given class.
    public function hasPushed(string $job): bool {
        return !C\is_empty($this->pushed($job));
    }

    // Resolve a queue connection instance: the fake itself.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function connection(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ ?string $value = null): this {
        return $this;
    }

    // Get the size of the queue: the jobs pushed onto exactly that queue.
    // Laravel's null counts the jobs pushed without a queue, which are
    // recorded on the default queue here.
    public function size(?string $queue = null): int {
        $queue ??= 'default';
        return C\count(
            Vec\filter(
                $this->jobs,
                $record ==> $record['job']['queue'] === $queue,
            ),
        );
    }

    // Get the number of pending jobs.
    public function pendingSize(?string $queue = null): int {
        return $this->size($queue);
    }

    // Get the number of delayed jobs.
    public function delayedSize(?string $queue = null): int {
        return C\count(self::onQueue($this->delayed, $queue));
    }

    // Get the number of reserved jobs.
    public function reservedSize(?string $queue = null): int {
        return C\count(self::onQueue($this->reserved, $queue));
    }

    // Get the total number of jobs: pending and reserved.
    public function totalSize(): int {
        return C\count($this->jobs) + C\count($this->reserved);
    }

    // Get the total number of pending jobs.
    public function totalPendingSize(): int {
        return C\count($this->jobs);
    }

    // Get the total number of delayed jobs.
    public function totalDelayedSize(): int {
        return C\count($this->delayed);
    }

    // Get the total number of reserved jobs.
    public function totalReservedSize(): int {
        return C\count($this->reserved);
    }

    // Get the pending jobs for the given queue.
    public function pendingJobs(
        ?string $queue = null,
    ): Collection<int, InspectedJob> {
        return $this->inspectJobs(self::onQueue($this->jobs, $queue));
    }

    // Get the delayed jobs for the given queue.
    public function delayedJobs(
        ?string $queue = null,
    ): Collection<int, InspectedJob> {
        return $this->inspectJobs(self::onQueue($this->delayed, $queue));
    }

    // Get the reserved jobs for the given queue.
    public function reservedJobs(
        ?string $queue = null,
    ): Collection<int, InspectedJob> {
        return $this->inspectJobs(self::onQueue($this->reserved, $queue));
    }

    // Get all pending jobs across all queues.
    public function allPendingJobs(): Collection<int, InspectedJob> {
        return $this->inspectJobs($this->jobs);
    }

    // Get all delayed jobs across all queues.
    public function allDelayedJobs(): Collection<int, InspectedJob> {
        return $this->inspectJobs($this->delayed);
    }

    // Get all reserved jobs across all queues.
    public function allReservedJobs(): Collection<int, InspectedJob> {
        return $this->inspectJobs($this->reserved);
    }

    // Convert recorded jobs into InspectedJob instances.
    protected function inspectJobs(
        vec<QueueFakeRecord> $jobs,
    ): Collection<int, InspectedJob> {
        return new Collection(Vec\map(
            $jobs,
            $record ==> new InspectedJob(
                $record['job']['id'],
                $record['job']['queue'],
                $record['job']['name'],
                0,
                dict[],
                $record['createdAt'],
            ),
        ));
    }

    // Get the creation timestamp of the oldest pending job.
    public function creationTimeOfOldestPendingJob(
        ?string $queue = null,
    ): ?int {
        $times = Vec\map(
            self::onQueue($this->jobs, $queue),
            $record ==> $record['createdAt'],
        );
        return Math\min($times);
    }

    /**
     * Push a new job onto the queue: record it if it should be faked, or
     * push it onto the JobQueue. A string job is pushed with $data as its
     * payload (JSON-encoded unless it is a string). Returns the job ID.
     */
    public async function push(
        QueuePushable $job,
        mixed $data = '',
        ?string $queue = null,
    ): Awaitable<string> {
        return await $this->pushWithDelay($job, $data, $queue, null);
    }

    private async function pushWithDelay(
        QueuePushable $job,
        mixed $data,
        ?string $queue,
        ?int $delay,
    ): Awaitable<string> {
        if ($this->serializeAndRestore)
            $job = $this->serializeAndRestoreJob($job);
        $dispatch = $this->dispatchFor($job, $data, $queue, $delay);
        if (!$this->shouldFakeJob($dispatch['name'])) {
            // The JobQueue's interceptor runs the push callbacks.
            $entry = $job is string
                ? shape('name' => $job, 'payload' => $dispatch['payload'])
                : $job->toQueueEntry();
            $target = $this->queue;
            $connection = $job is string ? null : $job->connection;
            $lane = $queue ?? ($job is string ? null : $job->queue);
            if ($connection is nonnull || $lane is nonnull)
                $target = $target->forRoute(
                    $connection ?? $target->getConnectionName(),
                    $lane,
                );
            return await $target->push(
                $entry['name'],
                $entry['payload'],
                $dispatch['delay'],
            );
        }
        $this->runCallbacks(
            $this->beforePushingCallbacks,
            $dispatch,
            $data,
            $queue,
        );
        $this->record($dispatch, $data);
        $this->runCallbacks(
            $this->afterPushingCallbacks,
            $dispatch,
            $data,
            $queue,
        );
        return $dispatch['id'];
    }

    // Determine if a job should be faked or actually dispatched.
    public function shouldFakeJob(string $job): bool {
        if ($this->shouldDispatchJob($job)) return false;
        $jobsToFake = $this->jobsToFake;
        return $jobsToFake is null || C\contains_key($jobsToFake, $job);
    }

    // Determine if a job should be pushed to the queue instead of faked.
    protected function shouldDispatchJob(string $job): bool {
        return C\contains_key($this->jobsToBeQueued, $job);
    }

    // Push a raw payload onto the queue.
    public function pushRaw(
        string $payload,
        ?string $queue = null,
        dict<string, mixed> $options = dict[],
    ): void {
        $this->rawPushes[] = shape(
            'payload' => $payload,
            'queue' => $queue,
            'options' => $options,
        );
    }

    // Push a new job onto the queue after (n) seconds.
    public async function later(
        int $delay,
        QueuePushable $job,
        mixed $data = '',
        ?string $queue = null,
    ): Awaitable<string> {
        return await $this->pushWithDelay($job, $data, $queue, $delay);
    }

    // Push a new job onto the queue.
    public function pushOn(
        string $queue,
        QueuePushable $job,
        mixed $data = '',
    ): Awaitable<string> {
        return $this->push($job, $data, $queue);
    }

    // Push a new job onto a specific queue after (n) seconds.
    public function laterOn(
        string $queue,
        int $delay,
        QueuePushable $job,
        mixed $data = '',
    ): Awaitable<string> {
        return $this->later($delay, $job, $data, $queue);
    }

    // Add a job to the reserved list, as a worker that took it would.
    public function reserve(QueuePushable $job, ?string $queue = null): void {
        if ($this->serializeAndRestore)
            $job = $this->serializeAndRestoreJob($job);
        $this->reserved[] = shape(
            'job' => $this->dispatchFor($job, '', $queue, null),
            'data' => '',
            'createdAt' => $this->currentTime(),
        );
    }

    // Pop the next job off of the queue: the fake has none.
    public function pop(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        ?string $queue = null,
    ): Awaitable<?\Illuminate\Queue\Jobs\Job> {
        return async {
            return null;
        };
    }

    // Push an array of jobs onto the queue; a command with a delay is
    // pushed later.
    public async function bulk(
        vec<QueuePushable> $jobs,
        mixed $data = '',
        ?string $queue = null,
    ): Awaitable<void> {
        foreach ($jobs as $job) {
            $delay = $job is string ? null : $job->delay;
            if ($delay is nonnull)
                await $this->later($delay, $job, $data, $queue);
            else await $this->push($job, $data, $queue);
        }
    }

    // Get the jobs that have been pushed, by job name.
    public function pushedJobs(): dict<string, vec<\Hacklar\QueueDispatch>> {
        return Dict\group_by(
            Vec\map($this->jobs, $record ==> $record['job']),
            $job ==> $job['name'],
        );
    }

    // Get the payloads that were pushed raw.
    public function rawPushes(): vec<QueueFakeRawPush> {
        return $this->rawPushes;
    }

    // Specify if jobs should be serialized and restored when being
    // "pushed" to the queue.
    public function serializeAndRestore(
        bool $serializeAndRestore = true,
    ): this {
        $this->serializeAndRestore = $serializeAndRestore;
        return $this;
    }

    // Serialize and unserialize the job to simulate the queueing process.
    protected function serializeAndRestoreJob(
        QueuePushable $job,
    ): QueuePushable {
        return $job is string
            ? $job
            : \Hacklar\QueuedCommand::unserialize($job->serialize());
    }

    // Clear the reserved jobs.
    public function clearReserved(): void {
        $this->reserved = vec[];
    }

    // Register a callback to be invoked before pushing a job.
    public function beforePushing(QueueFakePushCallback $callback): this {
        $this->beforePushingCallbacks[] = $callback;
        return $this;
    }

    // Register a callback to be invoked after pushing a job.
    public function afterPushing(QueueFakePushCallback $callback): this {
        $this->afterPushingCallbacks[] = $callback;
        return $this;
    }

    // Get the connection name for the queue: the fake has none.
    public function getConnectionName(): ?string {
        return null;
    }

    // Set the connection name for the queue.
    public function setConnectionName(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ string $name): this {
        return $this;
    }

    // Hack-only: the recorded jobs with this name, or every recorded job.
    public function jobs(?string $name = null): vec<\Hacklar\QueueDispatch> {
        $jobs = Vec\map($this->jobs, $record ==> $record['job']);
        return $name is null
            ? $jobs
            : Vec\filter($jobs, $job ==> self::matches($name, $job['name']));
    }

    // Hack-only: assert a job was pushed with this chain of job names.
    public function assertChained(string $head, vec<string> $tail): void {
        foreach ($this->jobs($head) as $job) {
            $chain = $job['chain'] ?? null;
            if (
                $chain is nonnull &&
                Vec\map($chain, $entry ==> $entry['name']) === $tail
            )
                return;
        }
        invariant_violation(
            'No dispatched chain starts with %s and follows the expected order',
            $head,
        );
    }

    // The manager methods, forwarded to the QueueManager.

    public function route(
        \Illuminate\Queue\QueueRouteClasses $class,
        ?string $queue = null,
        ?string $connection = null,
    ): void {
        $this->manager->route($class, $queue, $connection);
    }

    public function forward(
        \Illuminate\Queue\QueueForwards $queue,
        ?string $to = null,
        ?string $connection = null,
    ): void {
        $this->manager->forward($queue, $to, $connection);
    }

    public function queueRoutes(): \Illuminate\Queue\QueueRoutes {
        return $this->manager->queueRoutes();
    }

    public function before(
        (function(JobProcessing): Awaitable<void>) $callback,
    ): void {
        $this->manager->before($callback);
    }

    public function after(
        (function(JobProcessed): Awaitable<void>) $callback,
    ): void {
        $this->manager->after($callback);
    }

    public function exceptionOccurred(
        (function(JobExceptionOccurred): Awaitable<void>) $callback,
    ): void {
        $this->manager->exceptionOccurred($callback);
    }

    public function looping(
        (function(Looping): Awaitable<void>) $callback,
    ): void {
        $this->manager->looping($callback);
    }

    public function failing(
        (function(JobFailed): Awaitable<void>) $callback,
    ): void {
        $this->manager->failing($callback);
    }

    public function starting(
        (function(WorkerStarting): Awaitable<void>) $callback,
    ): void {
        $this->manager->starting($callback);
    }

    public function stopping(
        (function(WorkerStopping): Awaitable<void>) $callback,
    ): void {
        $this->manager->stopping($callback);
    }

    public function whenJobRunsLongerThan(
        \Illuminate\Queue\JobDurationThreshold $threshold,
        (function(\Hacklar\JobDelivery, float): Awaitable<void>) $handler,
    ): void {
        $this->manager->whenJobRunsLongerThan($threshold, $handler);
    }

    public function pause(string $connection, string $queue): Awaitable<void> {
        return $this->manager->pause($connection, $queue);
    }

    public function pauseFor(
        string $connection,
        string $queue,
        \Illuminate\Queue\QueuePauseDuration $ttl,
    ): Awaitable<void> {
        return $this->manager->pauseFor($connection, $queue, $ttl);
    }

    public function pauseAll(): Awaitable<void> {
        return $this->manager->pauseAll();
    }

    public function resume(string $connection, string $queue): Awaitable<void> {
        return $this->manager->resume($connection, $queue);
    }

    public function resumeAll(): Awaitable<void> {
        return $this->manager->resumeAll();
    }

    public function isPaused(
        string $connection,
        ?string $queue,
    ): Awaitable<bool> {
        return $this->manager->isPaused($connection, $queue);
    }

    public function getPausedQueues(
        string $connection,
        vec<string> $queues,
    ): Awaitable<vec<string>> {
        return $this->manager->getPausedQueues($connection, $queues);
    }

    public function addConnector(
        string $driver,
        \Illuminate\Queue\Connectors\ConnectorInterface $connector,
        ?string $defaultQueue = null,
    ): void {
        $this->manager->addConnector($driver, $connector, $defaultQueue);
    }

    public function connected(?string $name = null): bool {
        return $this->manager->connected($name);
    }

    public function getName(?string $connection = null): string {
        return $this->manager->getName($connection);
    }

    public function getDefaultDriver(): string {
        return $this->manager->getDefaultDriver();
    }

    public function setDefaultDriver(string $name): void {
        $this->manager->setDefaultDriver($name);
    }

    // Register a callback to add fields to each job payload.
    public function createPayloadUsing(
        ?\Illuminate\Queue\CreatePayloadCallback $callback,
    ): void {
        \Illuminate\Queue\Queue::createPayloadUsing($callback);
    }

    // Laravel's extend(): addConnector() under another name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function extend(
        string $driver,
        \Illuminate\Queue\Connectors\ConnectorInterface $connector,
        ?string $defaultQueue = null,
    ): void {
        $this->manager->extend($driver, $connector, $defaultQueue);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutInterruptionPolling(): void {
        $this->manager->withoutInterruptionPolling();
    }

    // The connection the queue routes give the command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveConnectionFromQueueRoute(
        \Hacklar\QueuedCommand $queueable,
    ): ?string {
        return $this->queueRoutes()->getConnection($queueable);
    }

    // The queue the queue routes give the command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveQueueFromQueueRoute(
        \Hacklar\QueuedCommand $queueable,
    ): ?string {
        return $this->queueRoutes()->getQueue($queueable);
    }

    // The container: the one given to setApplication(), else the global
    // instance.
    public function getApplication(): \Illuminate\Container\Container {
        return $this->app ?? \Illuminate\Container\Container::getInstance();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setApplication(
        \Illuminate\Container\Container $app,
    ): this {
        $this->app = $app;
        return $this;
    }

    // The queue connection configuration, as Laravel's manager reads it.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getConfig(?string $name): mixed {
        if ($name is null || $name === 'null') return dict['driver' => 'null'];
        return $this->getApplication()
            ->get<\Illuminate\Config\Repository>()
            ->get('queue.connections.'.$name);
    }

    // The dispatch a pushed job is recorded as.
    private function dispatchFor(
        QueuePushable $job,
        mixed $data,
        ?string $queue,
        ?int $delay,
    ): \Hacklar\QueueDispatch {
        $now = $this->currentTime();
        if ($job is string) {
            $delay ??= 0;
            return shape(
                'id' => Str\replace(\Illuminate\Support\Str::uuid(), '-', ''),
                'name' => $job,
                'payload' => $data is string
                    ? $data
                    : \Hacklar\QueuedCommand::encodeJson($data),
                'available_at' => $now + $delay,
                'delay' => $delay,
                'connection' => $this->manager->getDefaultDriver(),
                'queue' => $queue ?? 'default',
            );
        }
        $delay ??= $job->delay ?? 0;
        $dispatch = shape(
            'id' => Str\replace(\Illuminate\Support\Str::uuid(), '-', ''),
            'name' => $job->entry['name'],
            'payload' => $job->entry['payload'],
            'available_at' => $now + $delay,
            'delay' => $delay,
            'connection' =>
                $job->connection ?? $this->manager->getDefaultDriver(),
            'queue' => $queue ?? $job->queue ?? 'default',
        );
        if (!C\is_empty($job->chained))
            $dispatch['chain'] = Vec\map(
                $job->chained,
                $link ==> \Hacklar\QueuedCommand::unserialize($link)->entry,
            );
        $batch = $job->batchId;
        if ($batch is nonnull) $dispatch['batch_id'] = $batch;
        return $dispatch;
    }

    private function record(\Hacklar\QueueDispatch $job, mixed $data): void {
        $record = shape(
            'job' => $job,
            'data' => $data,
            'createdAt' => $this->currentTime(),
        );
        $this->jobs[] = $record;
        if ($job['delay'] > 0) $this->delayed[] = $record;
    }

    private function runCallbacks(
        vec<QueueFakePushCallback> $callbacks,
        \Hacklar\QueueDispatch $job,
        mixed $data,
        ?string $queue,
    ): void {
        foreach ($callbacks as $callback)
            $callback($job, $data, $queue);
    }

    private function recordsFor(
        vec<QueueFakeRecord> $records,
        string $job,
        ?QueueFakeFilter $callback,
    ): vec<\Hacklar\QueueDispatch> {
        $matching = Vec\filter(
            $records,
            $record ==> self::matches($job, $record['job']['name']) &&
                (
                    $callback is null ||
                    $callback(
                        $record['job'],
                        $record['job']['queue'],
                        $record['data'],
                    )
                ),
        );
        return Vec\map($matching, $record ==> $record['job']);
    }

    // Whether a recorded job name is the job asked for. Closures are
    // asked for as CallQueuedClosure, as Laravel records them.
    private static function matches(string $job, string $name): bool {
        return $name === $job ||
            (
                $job === nameof \Illuminate\Queue\CallQueuedClosure &&
                Str\starts_with($name, 'queue.closure.')
            );
    }

    private static function onQueue(
        vec<QueueFakeRecord> $records,
        ?string $queue,
    ): vec<QueueFakeRecord> {
        return $queue is null
            ? $records
            : Vec\filter(
                $records,
                $record ==> $record['job']['queue'] === $queue,
            );
    }
}
