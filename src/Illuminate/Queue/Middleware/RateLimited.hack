namespace Illuminate\Queue\Middleware;

use namespace HH\Lib\Vec;
use type Illuminate\Cache\RateLimiter;
use type Illuminate\Cache\RateLimiting\{Limit, Unlimited};
use type Illuminate\Container\Container;

type RateLimitedLimit =
    shape('key' => string, 'maxAttempts' => int, 'decaySeconds' => int);

/**
 * Throttles a job by a named limiter registered on the container's
 * RateLimiter. The limiter callback receives the queue job. A limiter
 * that returns an HTTP response or nothing leaves the job unthrottled.
 */
<<__Sealed(RateLimitedWithRedis::class)>>
class RateLimited implements \HackCompat\Queue\JobMiddleware {
    // The rate limiter instance.
    protected RateLimiter $limiter;

    // The number of seconds before a job should be available again if the limit is exceeded.
    public ?int $releaseAfter = null;

    // Indicates if the job should be released if the limit is exceeded.
    public bool $shouldRelease = true;

    public function __construct(protected string $limiterName) {
        $this->limiter = Container::getInstance()->make<RateLimiter>();
    }

    // Process the job.
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        $limiter = $this->limiter->limiter($this->limiterName);
        if ($limiter is null) {
            await $next($job, $payload);
            return;
        }
        $response = $limiter($job);
        if ($response is Unlimited) {
            await $next($job, $payload);
            return;
        }
        if ($response is Limit) {
            $limits = vec[$response];
        } else if ($response is vec<_>) {
            $limits = $response;
        } else if ($response is dict<_, _>) {
            $limits = vec($response);
        } else {
            await $next($job, $payload);
            return;
        }
        await $this->handleJob(
            $job,
            $payload,
            $next,
            Vec\map(
                $limits,
                $limit ==> shape(
                    'key' => \hash(
                        'md5',
                        $this->limiterName.(string)$limit->key,
                    ) as string,
                    'maxAttempts' => $limit->maxAttempts,
                    'decaySeconds' => $limit->decaySeconds,
                ),
            ),
        );
    }

    // Handle a rate limited job.
    protected async function handleJob(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
        vec<RateLimitedLimit> $limits,
    ): Awaitable<void> {
        foreach ($limits as $limit) {
            if (
                await $this->limiter
                    ->tooManyAttempts($limit['key'], $limit['maxAttempts'])
            ) {
                await $this->releaseJob($job, $limit['key']);
                return;
            }
        }
        foreach ($limits as $limit)
            await $this->limiter->hit($limit['key'], $limit['decaySeconds']);
        await $next($job, $payload);
    }

    // Release the throttled job, unless dontRelease() was called.
    protected async function releaseJob(
        \Illuminate\Queue\Jobs\Job $job,
        string $key,
    ): Awaitable<void> {
        if (!$this->shouldRelease) return;
        $delay = $this->releaseAfter;
        if ($delay is null || $delay === 0)
            $delay = await $this->getTimeUntilNextRetry($key);
        $job->release($delay);
    }

    // Set the delay (in seconds) to release the job back to the queue.
    public function releaseAfter(int $releaseAfter): this {
        $this->releaseAfter = $releaseAfter;
        return $this;
    }

    // Do not release the job back to the queue if the limit is exceeded.
    public function dontRelease(): this {
        $this->shouldRelease = false;
        return $this;
    }

    // Get the number of seconds that should elapse before the job is retried.
    protected async function getTimeUntilNextRetry(
        string $key,
    ): Awaitable<int> {
        return (await $this->limiter->availableIn($key)) + 3;
    }
}
