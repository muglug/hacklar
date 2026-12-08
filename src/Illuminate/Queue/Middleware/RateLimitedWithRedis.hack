namespace Illuminate\Queue\Middleware;

use type Illuminate\Container\Container;
use type Illuminate\Redis\Limiters\DurationLimiter;
use type Illuminate\Redis\RedisManager;

/**
 * RateLimited over Redis duration limiters, on a connection of the
 * container's RedisManager.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class RateLimitedWithRedis extends RateLimited {
    use \Illuminate\Support\InteractsWithTime;

    // The timestamp of the end of the current duration by key.
    public dict<string, int> $decaysAt = dict[];

    public function __construct(
        string $limiterName,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?string $connectionName = null,
    ) {
        parent::__construct($limiterName);
    }

    // Hack-only: the settings a queued through() list carries.
    <<__Override>>
    public function toQueuePayload(): dict<string, mixed> {
        $settings = parent::toQueuePayload();
        $settings['connectionName'] = $this->connectionName;
        return $settings;
    }

    // Hack-only: the middleware a queued through() list describes.
    public static function fromRedisQueuePayload(
        dict<string, mixed> $settings,
    ): RateLimitedWithRedis {
        $connection = $settings['connectionName'] ?? null;
        return (
            new RateLimitedWithRedis(
                \HackCompat\Queue\QueuedMiddleware::string(
                    $settings,
                    'limiterName',
                ),
                $connection is string ? $connection : null,
            )
        )->restoreQueuedSettings($settings);
    }

    // Handle a rate limited job.
    <<__Override>>
    protected async function handleJob(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
        vec<RateLimitedLimit> $limits,
    ): Awaitable<void> {
        foreach ($limits as $limit) {
            if (
                await $this->tooManyAttempts(
                    $limit['key'],
                    $limit['maxAttempts'],
                    $limit['decaySeconds'],
                )
            ) {
                await $this->releaseJob($job, $limit['key']);
                return;
            }
        }
        foreach ($limits as $limit) {
            if (
                !await $this->acquire(
                    $limit['key'],
                    $limit['maxAttempts'],
                    $limit['decaySeconds'],
                )
            ) {
                await $this->releaseJob($job, $limit['key']);
                return;
            }
        }
        await $next($job, $payload);
    }

    // Determine if the given key has been "accessed" too many times.
    protected async function tooManyAttempts(
        string $key,
        int $maxAttempts,
        int $decaySeconds,
    ): Awaitable<bool> {
        $limiter = $this->durationLimiter($key, $maxAttempts, $decaySeconds);
        $result = await $limiter->tooManyAttempts();
        $this->decaysAt[$key] = $limiter->decaysAt;
        return $result;
    }

    // Attempt to acquire a lock for the given rate limiter key.
    protected async function acquire(
        string $key,
        int $maxAttempts,
        int $decaySeconds,
    ): Awaitable<bool> {
        $limiter = $this->durationLimiter($key, $maxAttempts, $decaySeconds);
        $result = await $limiter->acquire();
        $this->decaysAt[$key] = $limiter->decaysAt;
        return $result;
    }

    private function durationLimiter(
        string $key,
        int $maxAttempts,
        int $decaySeconds,
    ): DurationLimiter {
        return new DurationLimiter(
            Container::getInstance()
                ->make<RedisManager>()
                ->connection($this->connectionName ?? 'default'),
            $key,
            $maxAttempts,
            $decaySeconds,
        );
    }

    // Get the number of seconds that should elapse before the job is retried.
    <<__Override>>
    protected async function getTimeUntilNextRetry(
        string $key,
    ): Awaitable<int> {
        return ($this->decaysAt[$key] ?? 0) - $this->currentTime() + 3;
    }

    // Specify the Redis connection that should be used.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function connection(string $name): this {
        $this->connectionName = $name;
        return $this;
    }
}
