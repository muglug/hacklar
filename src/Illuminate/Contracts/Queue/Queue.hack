namespace Illuminate\Contracts\Queue;

/**
 * Laravel's queue contract, for the queue an application pushes to
 * (Hacklar\JobQueue) and the driver queues beneath it. A Hack job is a
 * registered handler name and its string payload, where Laravel pushes a
 * job object or class name with data. Each queue object is bound to one
 * queue name, so the size methods take no queue argument; pushOn and
 * laterOn open the connection's other queue. Not ported: pushRaw, since a
 * job is a handler name with its payload rather than a raw payload, pop(),
 * since the queue settles each claimed job itself, and setConnectionName,
 * since a queue's connection is fixed when it opens.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface Queue {
    // Get the size of the queue.
    public function size(): Awaitable<int>;

    // Get the number of pending jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pendingSize(): Awaitable<int>;

    // Get the number of delayed jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function delayedSize(): Awaitable<int>;

    // Get the number of reserved jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function reservedSize(): Awaitable<int>;

    // Get the creation timestamp of the oldest pending job, excluding delayed jobs.
    public function creationTimeOfOldestPendingJob(): Awaitable<?int>;

    // Push a new job onto the queue.
    public function push(string $job, string $data = ''): Awaitable<string>;

    // Push a new job onto the queue after (n) seconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function later(
        int $delay,
        string $job,
        string $data = '',
    ): Awaitable<string>;

    // Push a new job onto the given queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pushOn(
        string $queue,
        string $job,
        string $data = '',
    ): Awaitable<string>;

    // Push a new job onto the given queue after (n) seconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function laterOn(
        string $queue,
        int $delay,
        string $job,
        string $data = '',
    ): Awaitable<string>;

    // Push an array of jobs onto the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function bulk(vec<\Hacklar\QueueEntry> $jobs): Awaitable<void>;

    // Get the connection name for the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnectionName(): string;
}
