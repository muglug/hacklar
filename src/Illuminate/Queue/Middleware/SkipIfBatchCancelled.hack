namespace Illuminate\Queue\Middleware;

// Skips a batched job whose batch has been cancelled.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class SkipIfBatchCancelled implements \HackCompat\Queue\JobMiddleware {
    // Process the job.
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        $batch = await $job->batch();
        if ($batch?->cancelled() ?? false) return;
        await $next($job, $payload);
    }
}
