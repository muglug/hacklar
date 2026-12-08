namespace Illuminate\Cache;

use namespace HH\Lib\Math;
use type Illuminate\Contracts\Cache\LockTimeoutException;

/**
 * Laravel's abstract cache lock. Each store's lock subclass supplies
 * acquire, release, forceRelease and getCurrentOwner, all awaitable.
 *
 * Laravel's get() and block() take an optional callback and return true
 * when there is none; here acquire() covers the callback-less form, so the
 * callbacks are required and typed.
 */
abstract class Lock implements \Illuminate\Contracts\Cache\Lock {
    use \Illuminate\Support\InteractsWithTime;

    protected string $owner;
    protected int $sleepMilliseconds = 250;
    // Stands in for Carbon's test clock where a lock compares expiry times.
    protected ?\Hacklar\Clock $clock = null;

    // A lock on $name held for $seconds once acquired; 0 never expires.
    // Without an owner a random token is generated; pass the stored owner
    // to restore a lock another process acquired.
    public function __construct(
        protected string $name,
        protected int $seconds,
        ?string $owner = null,
    ) {
        $this->owner = $owner ?? \Illuminate\Support\Str::random();
    }

    abstract public function acquire(): Awaitable<bool>;

    abstract public function release(): Awaitable<bool>;

    // Releases the lock whoever holds it.
    abstract public function forceRelease(): Awaitable<void>;

    // The owner token currently holding the lock, if it is held.
    abstract protected function getCurrentOwner(): Awaitable<?string>;

    // Runs $callback if the lock is free, releasing it afterwards. Returns
    // null without running it when another owner holds the lock.
    public async function get<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<?T> {
        if (!await $this->acquire()) return null;
        try {
            return await $callback();
        } finally {
            await $this->release();
        }
    }

    // Waits up to $seconds for the lock, then runs $callback and releases
    // it. Throws LockTimeoutException if the lock stays held.
    public async function block<T>(
        int $seconds,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $sleepMilliseconds = $this->sleepMilliseconds;
        invariant(
            $seconds >= 0 &&
                $seconds <= Math\int_div(\PHP_INT_MAX, 1000000000) &&
                $sleepMilliseconds > 0 &&
                $sleepMilliseconds <= Math\int_div(\PHP_INT_MAX, 1000000),
            'Invalid lock wait or retry interval',
        );
        $timeout = $seconds * 1000000000;
        $sleep = $sleepMilliseconds * 1000000;
        $started = \clock_gettime_ns(\CLOCK_MONOTONIC);
        while (true) {
            $acquired = await $this->acquire();
            if ($acquired) break;
            $elapsed = \clock_gettime_ns(\CLOCK_MONOTONIC) - $started;
            if ($sleep >= $timeout - $elapsed)
                throw new LockTimeoutException(
                    'Timed out waiting for the cache lock ['.$this->name.']',
                );
            await \HH\Asio\usleep($sleepMilliseconds * 1000);
        }
        try {
            return await $callback();
        } finally {
            await $this->release();
        }
    }

    // Extends the lock's expiry, by default to its own duration.
    public async function refresh(?int $_seconds = null): Awaitable<bool> {
        throw new \RuntimeException(
            'This lock driver does not support refreshing locks.',
        );
    }

    public function owner(): string {
        return $this->owner;
    }

    public async function isLocked(): Awaitable<bool> {
        return (await $this->getCurrentOwner()) is nonnull;
    }

    public function isOwnedByCurrentProcess(): Awaitable<bool> {
        return $this->isOwnedBy($this->owner);
    }

    public async function isOwnedBy(?string $owner): Awaitable<bool> {
        return (await $this->getCurrentOwner()) === $owner;
    }

    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public function betweenBlockedAttemptsSleepFor(int $milliseconds): this {
        $this->sleepMilliseconds = $milliseconds;
        return $this;
    }
}
