namespace Illuminate\Contracts\Queue;

/**
 * Marks a job that holds a unique lock until it finishes processing.
 * Hacklar\JobQueue::startUnique and Illuminate\Bus\UniqueLock take the
 * lock for a job name and key.
 */
/* HAKANA_IGNORE[UnusedInterface] Laravel's marker, for application classes. */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface ShouldBeUnique {}
