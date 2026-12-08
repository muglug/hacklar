namespace Illuminate\Queue\Middleware;

/**
 * Skips the job when its condition holds. when() and unless() take the
 * condition's value where Laravel also takes a closure, since Hack cannot
 * mix a closure and a bool in one parameter.
 */
final class Skip implements \HackCompat\Queue\QueueableMiddleware {
    public function __construct(protected bool $skip = false) {}

    // Apply the middleware if the given condition is truthy.
    public static function when(bool $condition): Skip {
        return new self($condition);
    }

    // Apply the middleware unless the given condition is truthy.
    public static function unless(bool $condition): Skip {
        return new self(!$condition);
    }

    // Hack-only: the settings a queued through() list carries.
    public function toQueuePayload(): dict<string, mixed> {
        return dict['skip' => $this->skip];
    }

    // Hack-only: the middleware a queued through() list describes.
    public static function fromQueuePayload(
        dict<string, mixed> $settings,
    ): Skip {
        return new self(
            \HackCompat\Queue\QueuedMiddleware::bool($settings, 'skip'),
        );
    }

    // Handle the job.
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        if ($this->skip) return;
        await $next($job, $payload);
    }
}
