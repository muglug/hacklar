namespace HackCompat\Queue;

/**
 * A queue job middleware object. Laravel calls a job middleware's
 * handle($job, $next) by duck typing; the Illuminate\Queue\Middleware
 * classes implement this interface, and Middleware::wrap turns them into
 * the middleware closures Hacklar\JobQueue::manage takes. A middleware
 * receives the queue job and the job's payload string, and may call
 * release(), delete() or fail() on the job instead of calling $next.
 */
interface JobMiddleware {
    public function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void>;
}
