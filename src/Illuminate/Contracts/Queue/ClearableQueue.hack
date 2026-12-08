namespace Illuminate\Contracts\Queue;

/**
 * A queue whose jobs can be deleted. Each queue object is bound to one
 * queue name, so clear() takes none. It returns the number of jobs removed.
 */
interface ClearableQueue {
    // Delete all of the jobs from the queue.
    public function clear(): Awaitable<int>;
}
