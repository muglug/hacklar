namespace Illuminate\Queue\Middleware;

use type Illuminate\Container\Container;
use type Illuminate\Redis\Limiters\DurationLimiter;
use type Illuminate\Redis\RedisManager;

/**
 * ThrottlesExceptions over a Redis duration limiter, on a connection of
 * the container's RedisManager.
 */
final class ThrottlesExceptionsWithRedis extends ThrottlesExceptions {
    use \Illuminate\Support\InteractsWithTime;

    // The Redis connection that should be used.
    protected ?string $connectionName = null;

    // Process the job.
    <<__Override>>
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        $limiter = new DurationLimiter(
            Container::getInstance()
                ->make<RedisManager>()
                ->connection($this->connectionName ?? 'default'),
            $this->getKey($job),
            $this->maxAttempts,
            $this->decaySeconds,
        );
        if (await $limiter->tooManyAttempts()) {
            $job->release($limiter->decaysAt - $this->currentTime());
            return;
        }
        try {
            await $next($job, $payload);
            await $limiter->clear();
        } catch (\Throwable $throwable) {
            if (!$this->handlesException($throwable, $job)) return;
            await $limiter->acquire();
            $job->release(
                $this->getTimeUntilNextRetryAfterException($throwable),
            );
        }
    }

    // Specify the Redis connection that should be used.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function connection(string $name): this {
        $this->connectionName = $name;
        return $this;
    }
}
