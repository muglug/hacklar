namespace Illuminate\Contracts\Queue;

/**
 * Laravel's queue job contract. Payloads are the job's own string (JSON or
 * opaque), so payload() describes the delivery as a dict instead of
 * decoding a Laravel envelope. Not ported: fire(), since the queue runs
 * each job's registered handler itself.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface Job {
    // Get the UUID of the job.
    public function uuid(): ?string;

    // Get the job identifier.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getJobId(): string;

    // Get the decoded body of the job.
    public function payload(): dict<string, mixed>;

    // Release the job back into the queue after (n) seconds.
    public function release(int $delay = 0): void;

    // Determine if the job was released back into the queue.
    public function isReleased(): bool;

    // Delete the job from the queue.
    public function delete(): void;

    // Determine if the job has been deleted.
    public function isDeleted(): bool;

    // Determine if the job has been deleted or released.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isDeletedOrReleased(): bool;

    // Get the number of times the job has been attempted.
    public function attempts(): int;

    // Determine if the job has been marked as a failure.
    public function hasFailed(): bool;

    // Mark the job as "failed".
    public function markAsFailed(): void;

    // Delete the job, call the "failed" method, and raise the failed job event.
    public function fail(?\Throwable $e = null): void;

    // Get the number of times to attempt a job.
    public function maxTries(): ?int;

    // Get the maximum number of exceptions allowed, regardless of attempts.
    public function maxExceptions(): ?int;

    // Get the number of seconds the job can run.
    public function timeout(): ?int;

    // Get the timestamp indicating when the job should timeout.
    public function retryUntil(): ?int;

    // Get the name of the queued job class.
    public function getName(): string;

    // Get the resolved display name of the queued job class.
    public function resolveName(): string;

    // Get the class of the queued job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveQueuedJobClass(): string;

    // Get the name of the connection the job belongs to.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnectionName(): string;

    // Get the name of the queue the job belongs to.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getQueue(): string;

    // Get the raw body string for the job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRawBody(): string;
}
