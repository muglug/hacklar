namespace Illuminate\Contracts\Queue;

/**
 * Laravel's queue contract, for the queue an application pushes to
 * (Hacklar\JobQueue) and the driver queues beneath it. A Hack job is a
 * registered handler name and its string payload, where Laravel pushes a
 * job object or class name with data. Each queue object is bound to one
 * queue name, so the size methods take no queue argument. Not ported:
 * pushOn, laterOn and pushRaw, whose queue argument a bound queue cannot
 * honour, pop(), since the queue settles each claimed job itself, and
 * setConnectionName, since a queue's connection is fixed when it opens.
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

    // Get the connection name for the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnectionName(): string;
}
