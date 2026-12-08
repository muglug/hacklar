namespace Illuminate\Queue\Middleware;

// Skips a batched job whose batch has been cancelled.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class SkipIfBatchCancelled
    implements \HackCompat\Queue\QueueableMiddleware {
    // Hack-only: the settings a queued through() list carries.
    public function toQueuePayload(): dict<string, mixed> {
        return dict[];
    }

    // Hack-only: the middleware a queued through() list describes.
    public static function fromQueuePayload(
        dict<string, mixed> $_settings,
    ): SkipIfBatchCancelled {
        return new self();
    }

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
