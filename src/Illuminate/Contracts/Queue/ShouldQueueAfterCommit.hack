namespace Illuminate\Contracts\Queue;

/**
 * Marks a queued class that should be dispatched after the open database
 * transaction commits. Hacklar\JobQueue::enqueue already writes jobs
 * pushed inside a transaction to that transaction.
 */
/* HAKANA_IGNORE[UnusedInterface] Laravel's marker, for application classes. */
interface ShouldQueueAfterCommit extends ShouldQueue {}
