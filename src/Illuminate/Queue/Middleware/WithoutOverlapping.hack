namespace Illuminate\Queue\Middleware;

use type Illuminate\Support\TimeDelay;

use type Illuminate\Cache\Repository as Cache;
use type Illuminate\Container\Container;

/**
 * Prevents jobs that share a key from running at the same time, with a
 * lock from the container's cache repository. The lock key holds the job
 * name, as Laravel's holds the job class; Laravel hashes a display name
 * with xxh128, but a Hack job's name is its only name. Durations are
 * seconds or a DateTime/DateInterval.
 */
final class WithoutOverlapping
    implements \HackCompat\Queue\QueueableMiddleware {
    use \Illuminate\Support\InteractsWithTime;

    // The number of seconds before the lock should expire.
    public int $expiresAfter = 0;

    // The prefix of the lock key.
    public string $prefix = 'laravel-queue-overlap:';

    // Share the key across different jobs.
    public bool $shareKey = false;

    public function __construct(
        public string $key = '',
        public ?int $releaseAfter = 0,
        \Illuminate\Support\TimeDelayEnd $expiresAfter = 0,
    ) {
        $this->expiresAfter = $expiresAfter is int
            ? $expiresAfter
            : $this->secondsUntil($expiresAfter);
    }

    // Hack-only: the settings a queued through() list carries.
    public function toQueuePayload(): dict<string, mixed> {
        return dict[
            'key' => $this->key,
            'releaseAfter' => $this->releaseAfter,
            'expiresAfter' => $this->expiresAfter,
            'prefix' => $this->prefix,
            'shareKey' => $this->shareKey,
        ];
    }

    // Hack-only: the middleware a queued through() list describes.
    public static function fromQueuePayload(
        dict<string, mixed> $settings,
    ): WithoutOverlapping {
        $middleware = new self(
            \HackCompat\Queue\QueuedMiddleware::string($settings, 'key'),
            \HackCompat\Queue\QueuedMiddleware::optionalInt(
                $settings,
                'releaseAfter',
            ),
            \HackCompat\Queue\QueuedMiddleware::int($settings, 'expiresAfter'),
        );
        $middleware->prefix =
            \HackCompat\Queue\QueuedMiddleware::string($settings, 'prefix');
        $middleware->shareKey =
            \HackCompat\Queue\QueuedMiddleware::bool($settings, 'shareKey');
        return $middleware;
    }

    // Process the job.
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        $lock = Container::getInstance()
            ->make<Cache>()
            ->lock($this->getLockKey($job), $this->expiresAfter);
        if (await $lock->acquire()) {
            try {
                await $next($job, $payload);
            } finally {
                await $lock->release();
            }
        } else {
            $releaseAfter = $this->releaseAfter;
            if ($releaseAfter is nonnull) $job->release($releaseAfter);
        }
    }

    // Set the delay (in seconds) to release the job back to the queue.
    public function releaseAfter(int $releaseAfter): this {
        $this->releaseAfter = $releaseAfter;
        return $this;
    }

    // Do not release the job back to the queue if no lock can be acquired.
    public function dontRelease(): this {
        $this->releaseAfter = null;
        return $this;
    }

    // Set the maximum number of seconds that can elapse before the lock is released.
    public function expireAfter(TimeDelay $expiresAfter): this {
        $this->expiresAfter = $this->secondsUntil($expiresAfter);
        return $this;
    }

    // Set the prefix of the lock key.
    public function withPrefix(string $prefix): this {
        $this->prefix = $prefix;
        return $this;
    }

    // Indicate that the lock key should be shared across job classes.
    public function shared(): this {
        $this->shareKey = true;
        return $this;
    }

    // Get the lock key for the given job.
    public function getLockKey(\Illuminate\Queue\Jobs\Job $job): string {
        if ($this->shareKey) return $this->prefix.$this->key;
        return $this->prefix.$job->resolveName().':'.$this->key;
    }
}
