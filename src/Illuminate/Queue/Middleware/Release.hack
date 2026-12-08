namespace Illuminate\Queue\Middleware;

/**
 * Releases the job back onto the queue when its condition holds. when()
 * and unless() take the condition's value where Laravel also takes a
 * closure.
 */
final class Release implements \HackCompat\Queue\JobMiddleware {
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
