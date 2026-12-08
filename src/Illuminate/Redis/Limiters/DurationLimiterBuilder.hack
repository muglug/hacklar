namespace Illuminate\Redis\Limiters;

use type Illuminate\Contracts\Redis\LimiterTimeoutException;
use type Illuminate\Redis\Connections\Connection;

// Laravel's fluent builder for a Redis duration limiter, made by
// Connection::throttle().
final class DurationLimiterBuilder {
    use \Illuminate\Support\InteractsWithTime;

    // The maximum number of locks that can be obtained per time window.
    public int $maxLocks = 0;

    // The amount of time the lock window is maintained.
    public int $decay = 0;

    // The amount of time to block until a lock is available.
    public int $timeout = 3;

    // The number of milliseconds to wait between attempts.
    public int $sleep = 750;

    // Create a new builder instance.
    public function __construct(
        public Connection $connection,
        public string $name,
    ) {}

    // Set the maximum number of locks that can be obtained per time window.
    public function allow(int $maxLocks): this {
        $this->maxLocks = $maxLocks;
        return $this;
    }

    // Set the amount of time the lock window is maintained.
    public function every(\Illuminate\Cache\Ttl $decay): this {
        $this->decay = $this->secondsUntil($decay);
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
                new DurationLimiter(
                    $this->connection,
                    $this->name,
                    $this->maxLocks,
                    $this->decay,
                )
            )->blockWith($this->timeout, $callback, $this->sleep);
        } catch (LimiterTimeoutException $e) {
            if ($failure is null) throw $e;
            return await $failure($e);
        }
    }
}
