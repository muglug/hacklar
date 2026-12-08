namespace Illuminate\Console\Scheduling;

use type Illuminate\Contracts\Cache\{Factory as Cache, LockProvider, Store};

/**
 * Laravel's cache-backed overlap mutex. A store with locks holds a lock
 * for the event's expiry; any other store keeps a cache entry. Hack's
 * locks always report isLocked, so Laravel's get() fallback for locks
 * without it is not needed. DynamoDB is not ported, so every lock
 * provider uses locks.
 */
final class CacheEventMutex implements EventMutex, CacheAware {
    public ?string $store = null;

    public function __construct(public Cache $cache) {}

    public function create(Event $event): Awaitable<bool> {
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();
        if ($store is LockProvider && $this->shouldUseLocks($store)) {
            return $store->lock($event->mutexName(), $event->expiresAt * 60)
                ->acquire();
        }
        return
            $repository->add($event->mutexName(), true, $event->expiresAt * 60);
    }

    public function exists(Event $event): Awaitable<bool> {
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();
        if ($store is LockProvider && $this->shouldUseLocks($store)) {
            return $store->lock($event->mutexName(), $event->expiresAt * 60)
                ->isLocked();
        }
        return $repository->has($event->mutexName());
    }

    public async function forget(Event $event): Awaitable<void> {
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();
        if ($store is LockProvider && $this->shouldUseLocks($store)) {
            await $store->lock($event->mutexName(), $event->expiresAt * 60)
                ->forceRelease();
            return;
        }
        await $repository->forget($event->mutexName());
    }

    protected function shouldUseLocks(Store $store): bool {
        return $store is LockProvider;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function useStore(?string $store): this {
        $this->store = $store;
        return $this;
    }
}
