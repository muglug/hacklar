namespace Illuminate\Queue;

use type Illuminate\Support\TimeDelay;

use namespace HH\Lib\{C, Regex, SecureRandom, Str, Vec};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Collection;
use type Illuminate\Queue\Events\{JobQueued, JobQueueing};
use type Hacklar\{FailedJob, FailedJobData};

// A job pushed through a driver queue: a registered job name, or a queued
// bus command (Laravel's job object).
case type QueuePushable = string | \Hacklar\QueuedCommand;

// A createPayloadUsing hook: (connection, queue, payload) to the fields
// merged into the payload.
type CreatePayloadCallback = (function(
    string,
    ?string,
    dict<string, mixed>,
): dict<string, mixed>);

/**
 * Laravel's base driver queue, beneath the Hacklar\JobQueue an application
 * pushes to. A driver publishes and claims deliveries (a job name and its
 * payload string), and JobQueue reserves, settles and retries them, so
 * each driver implements publish, claim, finish, postpone and reject
 * where Laravel's drivers implement pushRaw, pop, and their jobs' delete
 * and release. Jobs pushed inside a transaction wait in the driver's
 * outbox until it commits. Each driver queue is opened for one queue name
 * (its default); forQueue() opens the same connection for another queue.
 *
 * Laravel's push, later, bulk, pushRaw and pop are ported on top: a
 * pushed job is a job name and its payload (or a QueuedCommand), and
 * createPayload wraps it in Laravel's payload JSON. pushRaw unwraps that
 * JSON again, publishing its job with its data as the delivery payload,
 * so a job pushed here runs exactly as one JobQueue pushes; the payload
 * uuid is the delivery ID (48 hex digits). createPayloadUsing fields reach
 * the JobQueueing and JobQueued events, not the stored delivery. Events go
 * to the dispatcher setEventDispatcher() gives, where Laravel resolves
 * 'events' from the container. Not ported: object job serialization (a
 * job is a registered name) and the unique and debounce lock rollback
 * callbacks, which JobQueue handles for its own pushes.
 */
abstract class Queue implements \Illuminate\Contracts\Queue\ClearableQueue {
    use \Illuminate\Support\InteractsWithTime;
    use Attributes\ReadsQueueAttributes;
    use \Illuminate\Support\Queue\Concerns\ResolvesQueueRoutes;

    // The IoC container instance.
    protected ?\Illuminate\Container\Container $container = null;

    // The connection name for the queue.
    protected string $connectionName = '';

    // The original configuration for the queue.
    protected dict<string, mixed> $config = dict[];

    // Indicates that jobs should be dispatched after all database transactions have committed.
    protected ?bool $dispatchAfterCommit = null;

    // The name of the default queue.
    protected string $default = 'default';

    // Hack-only: where JobQueueing and JobQueued go (Laravel's 'events').
    protected ?Dispatcher<WorkerEvent> $queueEvents = null;

    // The create payload callbacks.
    private static vec<CreatePayloadCallback> $createPayloadCallbacks = vec[];

    // Hack-only: this connection opened for another queue. A driver that
    // holds one queue only serves its default.
    public function forQueue(string $queue): Queue {
        invariant(
            $queue === $this->default,
            'This queue connection cannot open the %s queue',
            $queue,
        );
        return $this;
    }

    // Hack-only: give a queue this one opened the same container, config,
    // event dispatcher and after-commit setting.
    protected function copySettingsTo<T as Queue>(T $queue): T {
        $queue->container = $this->container;
        $queue->config = $this->config;
        $queue->dispatchAfterCommit = $this->dispatchAfterCommit;
        $queue->queueEvents = $this->queueEvents;
        return $queue;
    }

    // Push a new job onto the queue.
    public function push(
        QueuePushable $job,
        string $data = '',
        ?string $queue = null,
    ): Awaitable<string> {
        $resolved = $this->resolveQueue($queue);
        return $this->enqueueUsing(
            $job,
            $this->createPayload($job, $resolved, $data),
            $queue,
            null,
            ($payload, $queue, $_delay) ==> $this->pushRaw($payload, $queue),
        );
    }

    // Push a new job onto a specific queue.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function pushOn(
        string $queue,
        QueuePushable $job,
        string $data = '',
    ): Awaitable<string> {
        return $this->push($job, $data, $queue);
    }

    // Push a new job onto the queue after (n) seconds: a number of seconds,
    // a DateTimeInterface or a DateInterval.
    public function later(
        TimeDelay $delay,
        QueuePushable $job,
        string $data = '',
        ?string $queue = null,
    ): Awaitable<string> {
        $resolved = $this->resolveQueue($queue);
        return $this->enqueueUsing(
            $job,
            $this->createPayload($job, $resolved, $data, $delay),
            $queue,
            $delay,
            ($payload, $queue, $_) ==> $this->pushRaw(
                $payload,
                $queue,
                dict['delay' => $this->secondsUntil($delay)],
            ),
        );
    }

    // Push a new job onto a specific queue after (n) seconds.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function laterOn(
        string $queue,
        TimeDelay $delay,
        QueuePushable $job,
        string $data = '',
    ): Awaitable<string> {
        return $this->later($delay, $job, $data, $queue);
    }

    // Push an array of jobs onto the queue. Jobs dispatched after commit
    // are pushed one by one; the rest go to the driver's publishMany in
    // one call (one script on Redis, SendMessageBatch requests on SQS).
    public async function bulk(
        vec<QueuePushable> $jobs,
        string $data = '',
        ?string $queue = null,
    ): Awaitable<void> {
        list($afterCommit, $jobs) = $this->partitionJobsByAfterCommit($jobs);
        foreach ($afterCommit as $job)
            await $this->push($job, $data, $queue);
        if ($jobs === vec[]) return;
        $resolved = $this->resolveQueue($queue);
        $messages = vec[];
        $pushed = vec[];
        foreach ($jobs as $job) {
            $payload = $this->createPayload($job, $resolved, $data);
            list($id, $name, $body) = self::rawDelivery($payload);
            $pushed[] = tuple(
                $job is string ? $job : $job->entry['name'],
                $payload,
                $id,
            );
            $messages[] = shape(
                'id' => $id,
                'name' => $name,
                'payload' => $body,
                'at' => $this->currentTime(),
                'queued_at' => $this->currentTime(),
            );
        }
        foreach ($pushed as list($name, $payload, $_))
            await $this->raiseJobQueueingEvent(
                $resolved,
                $name,
                $payload,
                null,
            );
        await $this->forQueue($resolved)->publishMany($messages);
        foreach ($pushed as list($name, $payload, $id))
            await $this->raiseJobQueuedEvent(
                $resolved,
                $id,
                $name,
                $payload,
                null,
            );
    }

    /**
     * Push a raw payload onto the queue: Laravel's payload JSON, whose job
     * is published with its data as the delivery payload. The delay option
     * holds seconds.
     */
    public async function pushRaw(
        string $payload,
        ?string $queue = null,
        dict<string, mixed> $options = dict[],
    ): Awaitable<string> {
        list($id, $job, $data) = self::rawDelivery($payload);
        $delay = $options['delay'] ?? 0;
        invariant($delay is int, 'The delay option holds seconds.');
        await $this->forQueue($this->resolveQueue($queue))
            ->publishMessage(
                shape(
                    'id' => $id,
                    'name' => $job,
                    'payload' => $data,
                    'at' => $this->availableAt($delay),
                    'queued_at' => $this->currentTime(),
                ),
            );
        return $id;
    }

    // Hack-only: the delivery ID, job name and data of a raw payload.
    protected static function rawDelivery(
        string $payload,
    ): (string, string, string) {
        $decoded = self::decodePayload($payload);
        if ($decoded is null)
            throw new InvalidPayloadException('Unable to decode the payload');
        $job = $decoded['job'] ?? null;
        if (!($job is string) || $job === '')
            throw new InvalidPayloadException('The payload names no job');
        $uuid = $decoded['uuid'] ?? null;
        $data = $decoded['data'] ?? '';
        return tuple(
            $uuid is string && Regex\matches($uuid, re'/^[a-f0-9]{48}$/D')
                ? $uuid
                : self::newDeliveryId(),
            $job,
            $data is string ? $data : \Hacklar\QueuedCommand::encodeJson($data),
        );
    }

    // Hack-only: a payload's JSON object, or null.
    private static function decodePayload(
        string $payload,
    ): ?dict<arraykey, mixed> {
        $decoded = \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS);
        return $decoded is dict<_, _> ? $decoded : null;
    }

    // Hack-only: a new delivery ID.
    protected static function newDeliveryId(): string {
        return SecureRandom\string(48, '0123456789abcdef');
    }

    // Pop the next job off of the queue. Hacklar\JobQueue settles the jobs
    // it claims; a job popped here is settled with finish, postpone or
    // reject.
    public async function pop(?string $queue = null): Awaitable<?Jobs\Job> {
        $target = $this->forQueue($this->resolveQueue($queue));
        $reserved = await $target->claim();
        return $reserved is null
            ? null
            : $target->newJob(
                $reserved,
                $reserved['name'],
                $target->default,
                $this->connectionName,
                null,
                null,
            );
    }

    // Create a payload string from the given job and data.
    protected function createPayload(
        QueuePushable $job,
        string $queue,
        string $data = '',
        ?TimeDelay $delay = null,
    ): string {
        $value = $this->createPayloadArray($job, $queue, $data);
        $value['delay'] =
            $delay is nonnull ? $this->secondsUntil($delay) : null;
        $error = null;
        $payload = \json_encode_with_error(
            $value,
            inout $error,
            \JSON_UNESCAPED_UNICODE,
        );
        if ($error is nonnull || !($payload is string))
            throw new InvalidPayloadException(Str\format(
                'Unable to JSON encode payload for job [%s] on queue [%s]. Error (%d): %s',
                (string)($value['displayName'] ?? 'unknown'),
                $queue,
                $error[0] ?? 0,
                $error[1] ?? 'unknown',
            ));
        return $payload;
    }

    // Create a payload array from the given job and data.
    protected function createPayloadArray(
        QueuePushable $job,
        string $queue,
        string $data = '',
    ): dict<string, mixed> {
        return $job is string
            ? $this->createStringPayload($job, $queue, $data)
            : $this->createObjectPayload($job, $queue);
    }

    // Create a payload for a queued command: its queue entry, which is the
    // job itself or the envelope job that carries its batch and chain.
    protected function createObjectPayload(
        \Hacklar\QueuedCommand $job,
        string $queue,
    ): dict<string, mixed> {
        $entry = $job->toQueueEntry();
        // A codec job's typed JSON goes in data as an object, as Laravel's
        // command data does, and its display name is its class.
        $data = \HackCompat\Queue\JobCodec::envelopeData($entry['payload']);
        $commandName =
            $data is dict<_, _> ? ($data['commandName'] ?? null) : null;
        return $this->withCreatePayloadHooks($queue, dict[
            'uuid' => self::newDeliveryId(),
            'displayName' => $commandName is string
                ? $commandName
                : $this->getDisplayName($job->entry['name']),
            'job' => $entry['name'],
            'maxTries' => null,
            'maxExceptions' => null,
            'failOnTimeout' => false,
            'countCrashesAsExceptions' => false,
            'backoff' => null,
            'timeout' => null,
            'retryUntil' => null,
            'deleteWhenMissingModels' => false,
            'data' => $data,
            'createdAt' => $this->currentTime(),
        ]);
    }

    // Get the display name for the given job: a "Class@method" job's class.
    protected function getDisplayName(string $job): string {
        return Str\split($job, '@')[0];
    }

    // Get the maximum number of attempts a job class's Tries attribute declares.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getJobTries(class<mixed> $job): ?int {
        return static::getAttributeValue($job, Attributes\Tries::class)?->tries;
    }

    // Get the backoff a job class's Backoff attribute declares, as
    // comma-separated seconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getJobBackoff(class<mixed> $job): ?string {
        $backoff = static::getAttributeValue($job, Attributes\Backoff::class)
            ?->backoff;
        return $backoff is null
            ? null
            : Str\join(Vec\map($backoff, $seconds ==> (string)$seconds), ',');
    }

    // Get the expiration timestamp a job class's RetryFor attribute declares.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getJobExpiration(class<mixed> $job): ?int {
        $retryFor = static::getAttributeValue($job, Attributes\RetryFor::class);
        return
            $retryFor is null ? null : $this->availableAt($retryFor->retryFor);
    }

    // Determine if the job class should be encrypted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function jobShouldBeEncrypted(class<mixed> $job): bool {
        return \is_a(
            $job,
            nameof \Illuminate\Contracts\Queue\ShouldBeEncrypted,
            true,
        );
    }

    // Create a typical, string based queue payload array.
    protected function createStringPayload(
        string $job,
        string $queue,
        string $data,
    ): dict<string, mixed> {
        return $this->withCreatePayloadHooks($queue, dict[
            'uuid' => self::newDeliveryId(),
            'displayName' => $this->getDisplayName($job),
            'job' => $job,
            'maxTries' => null,
            'maxExceptions' => null,
            'failOnTimeout' => false,
            'backoff' => null,
            'timeout' => null,
            'data' => $data,
            'createdAt' => $this->currentTime(),
        ]);
    }

    // Register a callback to be executed when creating job payloads; null
    // clears them.
    public static function createPayloadUsing(
        ?CreatePayloadCallback $callback,
    ): void {
        if ($callback is null) self::$createPayloadCallbacks = vec[];
        else self::$createPayloadCallbacks[] = $callback;
    }

    // Create the given payload using any registered payload hooks.
    protected function withCreatePayloadHooks(
        ?string $queue,
        dict<string, mixed> $payload,
    ): dict<string, mixed> {
        foreach (self::$createPayloadCallbacks as $callback) {
            foreach (
                $callback($this->getConnectionName(), $queue, $payload) as
                    $key => $value
            )
                $payload[$key] = $value;
        }
        return $payload;
    }

    /**
     * Enqueue a job using the given callback. A job that should be
     * dispatched after commit waits for the open transaction of the
     * container's DatabaseTransactionsManager; its ID, the payload uuid,
     * is returned at once.
     */
    protected async function enqueueUsing(
        QueuePushable $job,
        string $payload,
        ?string $queue,
        ?TimeDelay $delay,
        (function(string, ?string, ?TimeDelay): Awaitable<string>) $callback,
    ): Awaitable<string> {
        $name = $job is string ? $job : $job->entry['name'];
        $resolved = $this->resolveQueue($queue);
        $push = async () ==> {
            await $this->raiseJobQueueingEvent(
                $resolved,
                $name,
                $payload,
                $delay,
            );
            $id = await $callback($payload, $queue, $delay);
            await $this->raiseJobQueuedEvent(
                $resolved,
                $id,
                $name,
                $payload,
                $delay,
            );
            return $id;
        };
        $container = $this->container;
        if (
            $this->shouldDispatchAfterCommit($job) &&
            $container is nonnull &&
            $container->bound<
                \Illuminate\Database\DatabaseTransactionsManager,
            >()
        ) {
            $this->registerRollbackCallbacksForJobsThatDispatchAfterCommit(
                $job,
            );
            await $container
                ->make<\Illuminate\Database\DatabaseTransactionsManager>()
                ->addCallback(async () ==> {
                    await $push();
                });
            return self::rawDelivery($payload)[0];
        }
        return await $push();
    }

    // Determine if the job should be dispatched after all database
    // transactions have committed.
    protected function shouldDispatchAfterCommit(QueuePushable $job): bool {
        if ($job is \Hacklar\QueuedCommand && $job->afterCommit is nonnull)
            return $job->afterCommit;
        return $this->dispatchAfterCommit ?? false;
    }

    // Partition the jobs into those dispatched after commit and the rest.
    protected function partitionJobsByAfterCommit(
        vec<QueuePushable> $jobs,
    ): (vec<QueuePushable>, vec<QueuePushable>) {
        $container = $this->container;
        if (
            $container is null ||
            !$container->bound<
                \Illuminate\Database\DatabaseTransactionsManager,
            >()
        )
            return tuple(vec[], $jobs);
        return tuple(
            Vec\filter($jobs, $job ==> $this->shouldDispatchAfterCommit($job)),
            Vec\filter($jobs, $job ==> !$this->shouldDispatchAfterCommit($job)),
        );
    }

    // Register rollback callbacks for jobs dispatched after commit. Laravel
    // releases a unique or debounce lock the job took; JobQueue takes and
    // releases those locks for the pushes it makes, so a driver push has
    // none to release.
    protected function registerRollbackCallbacksForJobsThatDispatchAfterCommit(
        QueuePushable $job,
    ): void {}

    // Raise the job queueing event.
    protected async function raiseJobQueueingEvent(
        string $queue,
        string $job,
        string $payload,
        ?TimeDelay $delay,
    ): Awaitable<void> {
        $events = $this->queueEvents;
        if ($events is null) return;
        await $events->dispatch(new JobQueueing(
            $this->connectionName,
            $queue,
            $job,
            $payload,
            $delay is null ? 0 : $this->secondsUntil($delay),
        ));
    }

    // Raise the job queued event.
    protected async function raiseJobQueuedEvent(
        string $queue,
        string $jobId,
        string $job,
        string $payload,
        ?TimeDelay $delay,
    ): Awaitable<void> {
        $events = $this->queueEvents;
        if ($events is null) return;
        await $events->dispatch(new JobQueued(
            $this->connectionName,
            $queue,
            $jobId,
            $job,
            $payload,
            $delay is null ? 0 : $this->secondsUntil($delay),
        ));
    }

    // Resolve the queue a job goes to: the default, or the queue the
    // queue routes forward it to.
    protected function resolveQueue(?string $queue): string {
        return $this->queueRoutes()
            ->forwardedQueue($queue ?? $this->default, $this->connectionName);
    }

    // Get the connection name for the queue.
    public function getConnectionName(): string {
        return $this->connectionName;
    }

    // Set the connection name for the queue.
    public function setConnectionName(string $name): this {
        $this->connectionName = $name;
        return $this;
    }

    // Get the queue configuration array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConfig(): dict<string, mixed> {
        return $this->config;
    }

    // Set the queue configuration array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setConfig(dict<string, mixed> $config): this {
        $this->config = $config;
        return $this;
    }

    // Get the container instance being used by the connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getContainer(): ?\Illuminate\Container\Container {
        return $this->container;
    }

    // Set the IoC container instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setContainer(
        \Illuminate\Container\Container $container,
    ): void {
        $this->container = $container;
    }

    // Hack-only: the dispatcher for JobQueueing and JobQueued.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setEventDispatcher(Dispatcher<WorkerEvent> $events): this {
        $this->queueEvents = $events;
        return $this;
    }

    // Get the total size of all of the connection's queues. Drivers that
    // cannot list their queues report 0, as Laravel's SQS queue does.
    public async function totalSize(): Awaitable<int> {
        return 0;
    }

    // Get the total number of pending jobs across all queues.
    public async function totalPendingSize(): Awaitable<int> {
        return 0;
    }

    // Get the total number of delayed jobs across all queues.
    public async function totalDelayedSize(): Awaitable<int> {
        return 0;
    }

    // Get the total number of reserved jobs across all queues.
    public async function totalReservedSize(): Awaitable<int> {
        return 0;
    }

    // Get the pending jobs on the queue. Drivers that cannot list jobs
    // report none.
    public async function pendingJobs(
        ?string $queue = null,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return new Collection();
    }

    // Get the delayed jobs on the queue.
    public async function delayedJobs(
        ?string $queue = null,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return new Collection();
    }

    // Get the reserved jobs on the queue.
    public async function reservedJobs(
        ?string $queue = null,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return new Collection();
    }

    // Get the pending jobs across all queues.
    public async function allPendingJobs(
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return new Collection();
    }

    // Get the delayed jobs across all queues.
    public async function allDelayedJobs(
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return new Collection();
    }

    // Get the reserved jobs across all queues.
    public async function allReservedJobs(
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return new Collection();
    }

    // Get the creation timestamp of the oldest pending job, excluding
    // delayed jobs; drivers that cannot tell report null.
    public async function creationTimeOfOldestPendingJob(
        ?string $queue = null,
    ): Awaitable<?int> {
        return null;
    }

    // Get the size of the queue: its ready, delayed and reserved jobs.
    public async function size(?string $queue = null): Awaitable<int> {
        $status = await $this->statusOf($queue);
        return $status['ready'] + $status['delayed'] + $status['reserved'];
    }

    // Get the number of pending jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function pendingSize(?string $queue = null): Awaitable<int> {
        return (await $this->statusOf($queue))['ready'];
    }

    // Get the number of delayed jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function delayedSize(?string $queue = null): Awaitable<int> {
        return (await $this->statusOf($queue))['delayed'];
    }

    // Get the number of reserved jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function reservedSize(?string $queue = null): Awaitable<int> {
        return (await $this->statusOf($queue))['reserved'];
    }

    // The counts of this queue, or of another queue on the connection.
    private function statusOf(?string $queue): Awaitable<\Hacklar\QueueStatus> {
        return $queue is null
            ? $this->status()
            : $this->forQueue($this->resolveQueue($queue))->status();
    }

    // Create the job object for a delivery this queue claimed.
    abstract public function newJob(
        \Hacklar\QueueJob $reserved,
        string $name,
        string $queue,
        string $connection,
        ?\Hacklar\QueuedCommand $command,
        ?\Hacklar\JobPolicy $policy,
    ): Jobs\Job;

    abstract public function outbox(): \Hacklar\QueueOutbox;
    abstract public function publish(
        string $id,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<void>;
    public async function publishMessage(
        \Hacklar\QueueMessage $message,
    ): Awaitable<void> {
        await $this->publish(
            $message['id'],
            $message['name'],
            $message['payload'],
            $message['at'],
        );
    }
    public async function publishMany(
        vec<\Hacklar\QueueMessage> $messages,
    ): Awaitable<void> {
        foreach ($messages as $message)
            await $this->publishMessage($message);
    }
    abstract public function claim(): Awaitable<?\Hacklar\QueueJob>;
    abstract public function finish(
        \Hacklar\QueueJob $job,
        ?int $resumeAt,
    ): Awaitable<void>;
    public function retryAfter(): int {
        return 60;
    }
    public async function hold(
        \Hacklar\QueueJob $_job,
        int $_seconds,
    ): Awaitable<void> {}
    public async function postpone(
        \Hacklar\QueueJob $job,
        int $at,
    ): Awaitable<void> {
        await $this->finish($job, $at);
    }
    public async function reject(
        \Hacklar\QueueJob $_job,
        ?\Throwable $_failure = null,
    ): Awaitable<void> {}
    public async function forgetFailed(
        ?string $_id,
        int $_before,
    ): Awaitable<int> {
        throw new \LogicException(
            'This transport has no failed-job retention API',
        );
    }
    public static async function removeFailed(
        \Hacklar\Executor $db,
        string $table,
        ?string $id,
        int $before,
        \Hacklar\Sql $partition,
        \Hacklar\Sql $failed,
    ): Awaitable<int> {
        $sql = \Hacklar\Sql::raw('DELETE FROM ')
            ->then(\Hacklar\Sql::identifier($table))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then($failed)
            ->then(\Hacklar\Sql::value($before));
        if ($id is nonnull)
            $sql = $sql->then(\Hacklar\Sql::raw(' AND id = '))
                ->then(\Hacklar\Sql::value($id));
        $sql = $sql->then(\Hacklar\Sql::raw(' AND '))->then($partition);
        return (await $db->execute($sql))['affected'];
    }
    public async function clear(): Awaitable<int> {
        throw new \LogicException(
            'This queue transport does not support clearing',
        );
    }

    abstract public function status(): Awaitable<\Hacklar\QueueStatus>;
    abstract public function failed(): Awaitable<vec<\HackCompat\RawRow>>;

    public async function failedData(
        ?string $id,
    ): Awaitable<vec<FailedJobData>> {
        $rows = await $this->failed();
        $jobs = vec[];
        foreach ($rows as $row) {
            if ($id is null || ($row['id'] ?? null) === $id)
                $jobs[] = FailedJob::data($row);
        }
        return $jobs;
    }

    public async function failedCount(): Awaitable<int> {
        return \HH\Lib\C\count(await $this->failed());
    }

    abstract public function retry(string $id): Awaitable<bool>;
}
