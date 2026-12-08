namespace Illuminate\Console\Scheduling;

use type Illuminate\Contracts\Cache\{Factory as Cache, LockProvider, Store};

/**
 * Laravel's cache-backed single-server mutex. The claim for an event at a
 * given minute is a lock (or, without locks, a cache entry) named after
 * the event's mutex and the hour and minute, held for an hour. DynamoDB is
 * not ported, so every lock provider uses locks.
 */
final class CacheSchedulingMutex implements SchedulingMutex, CacheAware {
    public ?string $store = null;

    public function __construct(public Cache $cache) {}

    public function create(
        Event $event,
        \DateTimeInterface $time,
    ): Awaitable<bool> {
        $mutexName = $event->mutexName().$time->format('Hi');
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();
        if ($store is LockProvider && $this->shouldUseLocks($store)) {
            return $store->lock($mutexName, 3600)->acquire();
        }
        return $repository->add($mutexName, true, 3600);
    }

    public async function exists(
        Event $event,
        \DateTimeInterface $time,
    ): Awaitable<bool> {
        $mutexName = $event->mutexName().$time->format('Hi');
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();
        if ($store is LockProvider && $this->shouldUseLocks($store)) {
            $ran = await $store->lock($mutexName, 3600)->get(async () ==> true);
            return $ran is null;
        }
        return await $repository->has($mutexName);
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
