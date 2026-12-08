namespace Illuminate\Queue\Jobs;

use namespace HH\Lib\Math;
use type Illuminate\Queue\{ManuallyFailedException, TimeoutExceededException};

/**
 * Laravel's queue job: one attempt at a delivery, which the job's handler
 * and middleware receive. Hacklar\JobQueue claims the delivery, runs the
 * registered handler and settles the delivery through its driver queue
 * after the handler returns, so delete(), release() and fail() mark the
 * job, as Laravel's flags do, and the queue applies the mark: a released
 * job is postponed by its delay, a deleted job is removed (and counts as
 * a success for its batch and chain), and a failed job is failed without
 * further retries and its failed handler and JobFailed event run. Laravel's
 * drivers delete or release at once and resolve the job class from the
 * payload; fire() and the container accessors are not ported.
 *
 * The attempt also carries the Hack queue's own state: the attempt number,
 * the transaction a synchronous job runs inside, the bus command (with
 * Laravel's Queueable chain and Batchable batch ID) and the deadline that
 * check() and pause() enforce, since HHVM cannot interrupt a running job
 * as Laravel's pcntl alarm does.
 */
abstract class Job implements \Illuminate\Contracts\Queue\Job {
    use \Illuminate\Support\InteractsWithTime;

    // Indicates if the job has been deleted.
    protected bool $deleted = false;

    // Indicates if the job has been released.
    protected bool $released = false;

    // Indicates if the job has failed.
    protected bool $failed = false;

    // The delay release() asked for, in seconds.
    public ?int $releaseDelay = null;

    // The exception fail() recorded.
    public ?\Throwable $failedWith = null;

    private ?int $deadline = null;

    public function __construct(
        public string $id,
        public string $name,
        public string $queue,
        public int $number,
        public string $connection = 'database',
        public ?\Hacklar\Transaction $transaction = null,
        protected ?\Hacklar\QueuedCommand $command = null,
        protected ?\Hacklar\JobPolicy $policy = null,
        protected string $rawBody = '',
    ) {}

    // Get the job identifier.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getJobId(): string {
        return $this->id;
    }

    // Get the raw body of the job: its stored payload string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRawBody(): string {
        return $this->rawBody;
    }

    // Get the UUID of the job: each delivery ID is unique.
    public function uuid(): ?string {
        return $this->id;
    }

    // Delete the job from the queue.
    public function delete(): void {
        $this->deleted = true;
    }

    // Determine if the job has been deleted.
    public function isDeleted(): bool {
        return $this->deleted;
    }

    // Release the job back into the queue after (n) seconds.
    public function release(int $delay = 0): void {
        invariant($delay >= 0, 'Invalid release delay');
        $this->released = true;
        $this->releaseDelay = $delay;
    }

    // Determine if the job was released back into the queue.
    public function isReleased(): bool {
        return $this->released;
    }

    // Determine if the job has been deleted or released.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isDeletedOrReleased(): bool {
        return $this->isDeleted() || $this->isReleased();
    }

    // Determine if the job has been marked as a failure.
    public function hasFailed(): bool {
        return $this->failed;
    }

    // Mark the job as "failed".
    public function markAsFailed(): void {
        $this->failed = true;
    }

    /**
     * Delete the job, call its failed handler and raise the failed job
     * event. The queue does these when the handler returns, with
     * ManuallyFailedException when no exception is given.
     */
    public function fail(?\Throwable $e = null): void {
        $this->markAsFailed();
        if ($this->isDeleted()) return;
        $this->failedWith = $e ?? new ManuallyFailedException();
        $this->delete();
    }

    // The exception the job failed with, for the queue to report.
    public function failure(): ?\Throwable {
        return $this->failed ? $this->failedWith : null;
    }

    // Get the number of times the job has been attempted.
    public function attempts(): int {
        return $this->number;
    }

    // Get the decoded body of the job: a description of the delivery, with
    // the job's own payload string under data.
    public function payload(): dict<string, mixed> {
        $payload = dict[
            'uuid' => $this->uuid(),
            'displayName' => $this->name,
            'job' => $this->name,
            'maxTries' => $this->maxTries(),
            'maxExceptions' => $this->maxExceptions(),
            'failOnTimeout' => $this->shouldFailOnTimeout(),
            'backoff' => $this->backoff(),
            'timeout' => $this->timeout(),
            'retryUntil' => $this->retryUntil(),
            'data' => $this->command?->entry['payload'] ?? $this->rawBody,
        ];
        $batchId = $this->batchId();
        if ($batchId is nonnull) $payload['batchId'] = $batchId;
        return $payload;
    }

    // Get the number of times to attempt a job.
    public function maxTries(): ?int {
        $tries = $this->policy?->tries;
        return $tries === 0 ? null : $tries;
    }

    // Get the number of times to attempt a job after an exception.
    public function maxExceptions(): ?int {
        return $this->policy?->maxErrors;
    }

    // Determine if the job should fail when it timeouts.
    public function shouldFailOnTimeout(): bool {
        return $this->policy?->failOnTimeout ?? false;
    }

    // The number of seconds to wait before retrying a job that encountered
    // an uncaught exception, as a comma-separated list.
    public function backoff(): ?string {
        $policy = $this->policy;
        if ($policy is null) return null;
        $delays = $policy->backoffDelays();
        return $delays === vec[] ? null : \HH\Lib\Str\join($delays, ',');
    }

    // Get the number of seconds the job can run.
    public function timeout(): ?int {
        $timeout = $this->policy?->timeoutMs;
        return $timeout is null ? null : (int)Math\ceil($timeout / 1000.0);
    }

    // Get the timestamp indicating when the job should timeout.
    public function retryUntil(): ?int {
        $window = $this->policy?->retryFor;
        return $window is null ? null : $this->currentTime() + $window;
    }

    // Get the name of the queued job class.
    public function getName(): string {
        return $this->name;
    }

    // Get the resolved display name of the queued job class.
    public function resolveName(): string {
        return JobName::resolve($this->getName(), $this->payload());
    }

    // Get the class of the queued job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveQueuedJobClass(): string {
        return JobName::resolveClassName($this->getName(), $this->payload());
    }

    // Get the name of the connection the job belongs to.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnectionName(): string {
        return $this->connection;
    }

    // Get the name of the queue the job belongs to.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getQueue(): string {
        return $this->queue;
    }

    // The bus command this attempt runs.
    public function command(): ?\Hacklar\QueuedCommand {
        return $this->command;
    }

    // The ID of the batch the job belongs to.
    public function batchId(): ?string {
        return $this->command?->batchId;
    }

    // The batch the job belongs to, as Laravel's Batchable::batch().
    public async function batch(): Awaitable<?\Illuminate\Bus\Batch> {
        $command = $this->command;
        if ($command is null) return null;
        return await $command->batch();
    }

    // Prepend a job to the chain, as Laravel's Queueable::prependToChain().
    public function prependToChain(\Illuminate\Bus\Chainable $job): void {
        $this->requireCommand()->prependToChain($job);
    }

    // Append a job to the chain, as Laravel's Queueable::appendToChain().
    public function appendToChain(\Illuminate\Bus\Chainable $job): void {
        $this->requireCommand()->appendToChain($job);
    }

    private function requireCommand(): \Hacklar\QueuedCommand {
        $command = $this->command;
        invariant($command is nonnull, 'The attempt has no bus command');
        return $command;
    }

    // Starts the attempt's deadline; zero means no timeout.
    public function begin(int $timeoutMs): void {
        if ($timeoutMs === 0) {
            $this->deadline = null;
            return;
        }
        $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
        invariant(
            $timeoutMs > 0 &&
                $timeoutMs <= Math\int_div(\PHP_INT_MAX - $now, 1000000),
            'Invalid job timeout',
        );
        $this->deadline = $now + $timeoutMs * 1000000;
    }

    // Throws TimeoutExceededException once the deadline has passed.
    public function check(): void {
        $deadline = $this->deadline;
        if (
            $deadline is nonnull &&
            \clock_gettime_ns(\CLOCK_MONOTONIC) >= $deadline
        )
            throw TimeoutExceededException::forJob($this);
    }

    // Sleeps without passing the deadline.
    public async function pause(int $milliseconds): Awaitable<void> {
        invariant(
            $milliseconds >= 0 &&
                $milliseconds <= Math\int_div(\PHP_INT_MAX, 1000),
            'Invalid job sleep',
        );
        $this->check();
        $micros = $milliseconds * 1000;
        $deadline = $this->deadline;
        if ($deadline is nonnull) {
            $nanoseconds = $deadline - \clock_gettime_ns(\CLOCK_MONOTONIC);
            $remaining = (int)Math\ceil($nanoseconds / 1000.0);
            $micros = Math\maxva(0, Math\minva($micros, $remaining));
        }
        await \HH\Asio\usleep($micros);
        $this->check();
    }
}
