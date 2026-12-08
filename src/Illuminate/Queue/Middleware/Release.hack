namespace Illuminate\Queue\Middleware;

/**
 * Releases the job back onto the queue when its condition holds. when()
 * and unless() take the condition's value where Laravel also takes a
 * closure.
 */
final class Release implements \HackCompat\Queue\QueueableMiddleware {
    public function __construct(
        protected bool $release = false,
        protected int $releaseAfter = 0,
    ) {}

    // Apply the middleware if the given condition is truthy.
    public static function when(
        bool $condition,
        int $releaseAfter = 0,
    ): Release {
        return new self($condition, $releaseAfter);
    }

    // Apply the middleware unless the given condition is truthy.
    public static function unless(
        bool $condition,
        int $releaseAfter = 0,
    ): Release {
        return new self(!$condition, $releaseAfter);
    }

    // Hack-only: the settings a queued through() list carries.
    public function toQueuePayload(): dict<string, mixed> {
        return dict[
            'release' => $this->release,
            'releaseAfter' => $this->releaseAfter,
        ];
    }

    // Hack-only: the middleware a queued through() list describes.
    public static function fromQueuePayload(
        dict<string, mixed> $settings,
    ): Release {
        return new self(
            \HackCompat\Queue\QueuedMiddleware::bool($settings, 'release'),
            \HackCompat\Queue\QueuedMiddleware::int($settings, 'releaseAfter'),
        );
    }

    // Handle the job.
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        if ($this->release) {
            $job->release($this->releaseAfter);
            return;
        }
        await $next($job, $payload);
    }
}
