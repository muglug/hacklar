namespace Illuminate\Cache;

use namespace HH\Lib\C;
use type Illuminate\Cache\Events\CacheFailedOver;
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};
use type Illuminate\Events\Dispatcher;

/**
 * Laravel's failover store: each operation runs on the first named store
 * that answers, dispatching CacheFailedOver the first time a store fails.
 */
final class FailoverStore
    extends TaggableStore
    implements \HackCompat\Cache\AddsItems, CanFlushLocks, LockProvider {
    protected vec<string> $failingCaches = vec[];

    public function __construct(
        protected CacheManager $cache,
        protected ?Dispatcher<RepositoryEvent> $events,
        protected vec<string> $stores,
    ) {}

    public function get(string $key): Awaitable<mixed> {
        return $this->attemptOnAllStores($s ==> $s->get($key));
    }

    public function many(vec<string> $keys): Awaitable<dict<string, mixed>> {
        return $this->attemptOnAllStores($s ==> $s->many($keys));
    }

    public function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return
            $this->attemptOnAllStores($s ==> $s->put($key, $value, $seconds));
    }

    public function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        return $this->attemptOnAllStores($s ==> $s->putMany($values, $seconds));
    }

    public function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return
            $this->attemptOnAllStores($s ==> $s->add($key, $value, $seconds));
    }

    public function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->attemptOnAllStores($s ==> $s->increment($key, $value));
    }

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->attemptOnAllStores($s ==> $s->decrement($key, $value));
    }

    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->attemptOnAllStores($s ==> $s->forever($key, $value));
    }

    // The first store's lock that can be made. Building a lock does no
    // I/O, so this fails over without dispatching CacheFailedOver.
    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): Lock {
        $lastException = null;
        foreach ($this->stores as $store) {
            try {
                return $this->store($store)->lock($name, $seconds, $owner);
            } catch (\Throwable $e) {
                $lastException = $e;
            }
        }
        throw $lastException ??
            new \RuntimeException('All failover cache stores failed.');
    }

    public function restoreLock(string $name, string $owner): Lock {
        return $this->lock($name, 0, $owner);
    }

    public function touch(string $key, int $seconds): Awaitable<bool> {
        return $this->attemptOnAllStores($s ==> $s->touch($key, $seconds));
    }

    public function forget(string $key): Awaitable<bool> {
        return $this->attemptOnAllStores($s ==> $s->forget($key));
    }

    public function flush(): Awaitable<bool> {
        return $this->attemptOnAllStores($s ==> $s->flush());
    }

    public async function flushLocks(): Awaitable<bool> {
        $result = true;
        foreach ($this->stores as $store) {
            $underlyingStore = $this->store($store)->getStore();
            if ($underlyingStore is CanFlushLocks) {
                if (!await $underlyingStore->flushLocks()) $result = false;
            }
        }
        return $result;
    }

    // Remove all expired tag set entries from the first Redis backing
    // store.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function flushStaleTags(): Awaitable<void> {
        foreach ($this->stores as $store) {
            $underlyingStore = $this->store($store)->getStore();
            if ($underlyingStore is RedisStore) {
                await $underlyingStore->flushStaleTags();
                break;
            }
        }
    }

    public function hasSeparateLockStore(): bool {
        return true;
    }

    public function getPrefix(): string {
        foreach ($this->stores as $store) {
            return $this->store($store)->getPrefix();
        }
        return '';
    }

    protected async function attemptOnAllStores<T>(
        (function(Repository): Awaitable<T>) $action,
    ): Awaitable<T> {
        $lastException = null;
        $failedCaches = vec[];
        try {
            foreach ($this->stores as $store) {
                try {
                    return await $action($this->store($store));
                } catch (\Throwable $e) {
                    $lastException = $e;
                    $failedCaches[] = $store;
                    $events = $this->events;
                    if (
                        $events is nonnull &&
                        !C\contains($this->failingCaches, $store)
                    ) {
                        await $events->dispatch(
                            new CacheFailedOver($store, $e),
                        );
                    }
                }
            }
        } finally {
            $this->failingCaches = $failedCaches;
        }
        throw $lastException ??
            new \RuntimeException('All failover cache stores failed.');
    }

    protected function store(string $store): Repository {
        return $this->cache->store($store);
    }
}
