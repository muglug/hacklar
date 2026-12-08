namespace Illuminate\Redis\Limiters;

use type Illuminate\Contracts\Redis\LimiterTimeoutException;
use type Illuminate\Redis\Connections\Connection;

// Laravel's fluent builder for a Redis concurrency limiter, made by
// Connection::funnel().
final class ConcurrencyLimiterBuilder {
    use \Illuminate\Support\InteractsWithTime;

    // The maximum number of entities that can hold the lock at once.
    public int $maxLocks = 0;

    // The number of seconds to maintain the lock until it is released.
    public int $releaseAfter = 60;

    // The amount of time to block until a lock is available.
    public int $timeout = 3;

    // The number of milliseconds to wait between attempts.
    public int $sleep = 250;

    // Create a new builder instance.
    public function __construct(
        public Connection $connection,
        public string $name,
    ) {}

    // Set the maximum number of locks that can be obtained per time window.
    public function limit(int $maxLocks): this {
        $this->maxLocks = $maxLocks;
        return $this;
    }

    // Set the number of seconds until the lock will be released.
    public function releaseAfter(\Illuminate\Cache\Ttl $releaseAfter): this {
        $this->releaseAfter = $this->secondsUntil($releaseAfter);
        return $this;
    }

    // Set the amount of time to block until a lock is available.
    public function block(int $timeout): this {
        $this->timeout = $timeout;
        return $this;
    }

    // The number of milliseconds to wait between lock acquisition attempts.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sleep(int $sleep): this {
        $this->sleep = $sleep;
        return $this;
    }

    // Execute the given callback if a lock is obtained, otherwise call the
    // failure callback.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function then<T>(
        (function(): Awaitable<T>) $callback,
        ?(function(LimiterTimeoutException): Awaitable<T>) $failure = null,
    ): Awaitable<T> {
        try {
            return await (
                new ConcurrencyLimiter(
                    $this->connection,
                    $this->name,
                    $this->maxLocks,
                    $this->releaseAfter,
                )
            )->block($this->timeout, $callback, $this->sleep);
        } catch (LimiterTimeoutException $e) {
            if ($failure is null) throw $e;
            return await $failure($e);
        }
    }
}
