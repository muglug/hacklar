namespace Illuminate\Cache\Limiters;

use type Illuminate\Cache\Lock;
use type Illuminate\Contracts\Cache\LockProvider;

/**
 * Laravel's cache-lock concurrency limiter: up to $maxLocks callbacks run
 * at once under the locks name1..nameN, each held for at most
 * $releaseAfter seconds. The callback is required, so block() returns its
 * result. A frozen Hacklar\Clock stands in for Carbon's test clock and for
 * Sleep::fake(syncWithCarbon: true): waits advance it instead of
 * sleeping.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's limiter is extended, as by test doubles. */
class ConcurrencyLimiter {
    public function __construct(
        protected LockProvider $store,
        protected string $name,
        protected int $maxLocks,
        protected int $releaseAfter,
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    // Waits up to $timeout seconds for a slot, retrying every $sleep
    // milliseconds, then runs $callback and frees the slot.
    public async function block<T>(
        int $timeout,
        (function(): Awaitable<T>) $callback,
        int $sleep = 250,
    ): Awaitable<T> {
        $starting = $this->currentTime();
        $id = \Illuminate\Support\Str::random(20);
        $slot = await $this->acquire($id);
        while ($slot is null) {
            if ($this->currentTime() - $timeout >= $starting)
                throw new LimiterTimeoutException();
            await $this->sleep($sleep);
            $slot = await $this->acquire($id);
        }
        try {
            $result = await $callback();
        } catch (\Throwable $exception) {
            await $this->release($slot);
            throw $exception;
        }
        await $this->release($slot);
        return $result;
    }

    // The first free slot's lock, or null when every slot is taken.
    protected async function acquire(string $id): Awaitable<?Lock> {
        for ($i = 1; $i <= $this->maxLocks; $i++) {
            $lock = $this->store
                ->lock($this->name.(string)$i, $this->releaseAfter, $id);
            if (await $lock->acquire()) return $lock;
        }
        return null;
    }

    protected async function release(Lock $lock): Awaitable<void> {
        await $lock->release();
    }

    protected async function sleep(int $milliseconds): Awaitable<void> {
        $clock = $this->clock;
        if ($clock is nonnull && $clock->isFrozen()) {
            $clock->advanceMicroseconds($milliseconds * 1000);
            return;
        }
        await \HH\Asio\usleep($milliseconds * 1000);
    }

    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }
}
