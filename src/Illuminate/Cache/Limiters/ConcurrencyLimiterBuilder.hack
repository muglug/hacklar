namespace Illuminate\Cache\Limiters;

use type Illuminate\Cache\Repository;
use type Illuminate\Contracts\Cache\LockProvider;

/**
 * Laravel's fluent builder for a cache concurrency limiter, made by
 * Repository::funnel(). The repository's clock reaches the limiter.
 */
final class ConcurrencyLimiterBuilder {
    use \Illuminate\Support\InteractsWithTime;

    public int $maxLocks = 0;
    public int $releaseAfter = 60;
    public int $timeout = 3;
    public int $sleep = 250;

    public function __construct(
        public Repository $connection,
        public string $name,
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    public function limit(int $maxLocks): this {
        $this->maxLocks = $maxLocks;
        return $this;
    }

    // Seconds, an interval or a time after which a held slot is freed.
    public function releaseAfter(\Illuminate\Cache\Ttl $releaseAfter): this {
        $this->releaseAfter = $this->secondsUntil($releaseAfter);
        return $this;
    }

    public function block(int $timeout): this {
        $this->timeout = $timeout;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sleep(int $sleep): this {
        $this->sleep = $sleep;
        return $this;
    }

    // Runs $callback in a slot; on timeout runs $failure if given.
    public async function then<T>(
        (function(): Awaitable<T>) $callback,
        ?(function(LimiterTimeoutException): Awaitable<T>) $failure = null,
    ): Awaitable<T> {
        try {
            return await $this->createLimiter()
                ->block($this->timeout, $callback, $this->sleep);
        } catch (LimiterTimeoutException $e) {
            if ($failure is null) throw $e;
            return await $failure($e);
        }
    }

    protected function createLimiter(): ConcurrencyLimiter {
        $store = $this->connection->getStore();
        invariant($store is LockProvider, 'The cache store must support locks');
        return new ConcurrencyLimiter(
            $store,
            $this->name,
            $this->maxLocks,
            $this->releaseAfter,
            $this->clock,
        );
    }

    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }
}
