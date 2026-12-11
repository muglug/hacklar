namespace Illuminate\Cache;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Cache\Events\{
    CacheEvent,
    CacheFailedOver,
    CacheFlushed,
    CacheFlushFailed,
    CacheFlushing,
    CacheHit,
    CacheLocksFlushed,
    CacheLocksFlushFailed,
    CacheLocksFlushing,
    CacheMissed,
    ForgettingKey,
    KeyForgetFailed,
    KeyForgotten,
    KeyWriteFailed,
    KeyWritten,
    RetrievingKey,
    RetrievingManyKeys,
    WritingKey,
    WritingManyKeys,
};
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider, Store};
use type Illuminate\Events\Dispatcher;

// Every event a cache repository or store dispatches.
case type RepositoryEvent = CacheEvent
    | CacheFlushing
    | CacheFlushed
    | CacheFlushFailed
    | CacheLocksFlushing
    | CacheLocksFlushed
    | CacheLocksFlushFailed
    | CacheFailedOver;

// A time to live: seconds, an interval from now, or an absolute time.
type Ttl = \Illuminate\Support\TimeDelay;

// Laravel's many() takes a list of keys, or keys mapped to defaults.
case type ManyKeys = vec<string> | dict<string, mixed>;

// One store's entry in the cache config (Laravel's cache.stores.<name>).
type CacheStoreConfig = shape(
    ?'driver' => string,
    ?'store' => string,
    ?'name' => string,
    ?'events' => bool,
    ?'prefix' => string,
    ?'serialize' => bool,
    ?'path' => string,
    ?'lock_path' => ?string,
    ?'permission' => ?int,
    ?'connection' => ?string,
    ?'lock_connection' => ?string,
    ?'table' => string,
    ?'lock_table' => string,
    ?'lock_lottery' => ?(int, int),
    ?'lock_timeout' => int,
    ?'stores' => vec<string>,
    ?'key' => string,
    // The storage driver's filesystem disk.
    ?'disk' => ?string,
    // The memcached driver's persistent connection id, SASL credentials,
    // options and servers.
    ?'persistent_id' => ?string,
    ?'sasl' => vec<string>,
    ?'options' => dict<int, mixed>,
    ?'servers' => vec<MemcachedServer>,
    ...
);

/**
 * Laravel's cache repository over a Store. Every operation is awaitable,
 * since stores do asynchronous I/O. Laravel's Closure defaults and
 * Closure TTLs are not taken: defaults are values and TTLs are Ttl
 * values. Macros, __call forwarding to the store and the incomplete-class
 * handler are not ported; the store methods callers need (lock,
 * restoreLock, flush, getPrefix) are forwarded explicitly.
 */
<<__Sealed(TaggedCache::class)>>
class Repository implements \Illuminate\Contracts\Cache\Repository {
    use \Illuminate\Support\InteractsWithTime;

    const string FLEXIBLE_CREATED_KEY_PREFIX =
        'illuminate:cache:flexible:created:';

    protected ?Dispatcher<RepositoryEvent> $events = null;
    protected ?int $default = 3600;

    public function __construct(
        protected Store $store,
        protected CacheStoreConfig $config = shape(),
        // TTLs given as times are measured against this clock, which tests
        // freeze where Laravel's set Carbon's test time.
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public async function has(string $key): Awaitable<bool> {
        return (await $this->get($key)) is nonnull;
    }

    public async function missing(string $key): Awaitable<bool> {
        return !await $this->has($key);
    }

    public async function get(
        string $key,
        mixed $default = null,
    ): Awaitable<mixed> {
        await $this->event(new RetrievingKey($this->getName(), $key));
        $value = await $this->store->get(await $this->itemKey($key));
        if ($value is null) {
            await $this->event(new CacheMissed($this->getName(), $key));
            return $default;
        }
        await $this->event(new CacheHit($this->getName(), $key, $value));
        return $value;
    }

    // Each key's item; a key mapped to a default gets it when missing.
    public async function many(ManyKeys $keys): Awaitable<dict<string, mixed>> {
        $defaults = $keys is vec<_> ? dict[] : $keys;
        $names = $keys is vec<_> ? $keys : Vec\keys($keys);
        await $this->event(new RetrievingManyKeys($this->getName(), $names));
        $itemKeys = vec[];
        foreach ($names as $name) {
            $itemKeys[] = await $this->itemKey($name);
        }
        $values = await $this->store->many($itemKeys);
        $results = dict[];
        foreach ($names as $index => $name) {
            $results[$name] = await $this->handleManyResult(
                $defaults,
                $name,
                $values[$itemKeys[$index]] ?? null,
            );
        }
        return $results;
    }

    public function getMultiple(
        vec<string> $keys,
        mixed $default = null,
    ): Awaitable<dict<string, mixed>> {
        $defaults = dict[];
        foreach ($keys as $key) {
            $defaults[$key] = $default;
        }
        return $this->many($defaults);
    }

    protected async function handleManyResult(
        dict<string, mixed> $keys,
        string $key,
        mixed $value,
    ): Awaitable<mixed> {
        if ($value is null) {
            await $this->event(new CacheMissed($this->getName(), $key));
            return $keys[$key] ?? null;
        }
        await $this->event(new CacheHit($this->getName(), $key, $value));
        return $value;
    }

    public async function pull(
        string $key,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        mixed $default = null,
    ): Awaitable<mixed> {
        $value = await $this->get($key, $default);
        await $this->forget($key);
        return $value;
    }

    public async function string(
        string $key,
        ?string $default = null,
    ): Awaitable<string> {
        $value = await $this->get($key, $default);
        if (!($value is string)) {
            throw new \InvalidArgumentException(Str\format(
                'Cache value for key [%s] must be a string, %s given.',
                $key,
                \gettype($value) as string,
            ));
        }
        return $value;
    }

    // Accepts integer strings, as filter_var(FILTER_VALIDATE_INT) does;
    // Redis returns numbers as strings.
    public async function integer(
        string $key,
        ?int $default = null,
    ): Awaitable<int> {
        $value = await $this->get($key, $default);
        if ($value is int) return $value;
        if (
            $value is string &&
            \HH\Lib\Regex\matches(
                Str\trim($value),
                re'/^[+-]?(0|[1-9][0-9]*)$/D',
            )
        ) {
            return (int)$value;
        }
        throw new \InvalidArgumentException(Str\format(
            'Cache value for key [%s] must be an integer, %s given.',
            $key,
            \gettype($value) as string,
        ));
    }

    public async function float(
        string $key,
        ?float $default = null,
    ): Awaitable<float> {
        $value = await $this->get($key, $default);
        if ($value is float) return $value;
        if ($value is int) return (float)$value;
        if ($value is string && \is_numeric(Str\trim($value)))
            return (float)$value;
        throw new \InvalidArgumentException(Str\format(
            'Cache value for key [%s] must be a float, %s given.',
            $key,
            \gettype($value) as string,
        ));
    }

    public async function boolean(
        string $key,
        ?bool $default = null,
    ): Awaitable<bool> {
        $value = await $this->get($key, $default);
        if (!($value is bool)) {
            throw new \InvalidArgumentException(Str\format(
                'Cache value for key [%s] must be a boolean, %s given.',
                $key,
                \gettype($value) as string,
            ));
        }
        return $value;
    }

    // A PHP array: dicts as they are, vecs keyed by position.
    public async function array(
        string $key,
        ?dict<arraykey, mixed> $default = null,
    ): Awaitable<dict<arraykey, mixed>> {
        $value = await $this->get($key, $default);
        if ($value is dict<_, _>) return $value;
        if ($value is vec<_>) return dict($value);
        throw new \InvalidArgumentException(Str\format(
            'Cache value for key [%s] must be an array, %s given.',
            $key,
            \gettype($value) as string,
        ));
    }

    // Stores the item for $ttl; null stores it forever, and a TTL that has
    // already passed forgets it.
    public async function put(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        if ($ttl is null) return await $this->forever($key, $value);
        $seconds = $this->getSeconds($ttl);
        if ($seconds <= 0) return await $this->forget($key);
        await $this->event(
            new WritingKey($this->getName(), $key, $value, $seconds),
        );
        $result = await $this->store
            ->put(await $this->itemKey($key), $value, $seconds);
        if ($result) {
            await $this->event(
                new KeyWritten($this->getName(), $key, $value, $seconds),
            );
        } else {
            await $this->event(
                new KeyWriteFailed($this->getName(), $key, $value, $seconds),
            );
        }
        return $result;
    }

    public function set(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        return $this->put($key, $value, $ttl);
    }

    public async function putMany(
        dict<string, mixed> $values,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        if ($ttl is null) return await $this->putManyForever($values);
        $seconds = $this->getSeconds($ttl);
        if ($seconds <= 0)
            return await $this->deleteMultiple(Vec\keys($values));
        await $this->event(new WritingManyKeys(
            $this->getName(),
            Vec\keys($values),
            vec($values),
            $seconds,
        ));
        $items = dict[];
        foreach ($values as $key => $value) {
            $itemKey = await $this->itemKey($key);
            $items[$itemKey] = $value;
        }
        $result = await $this->store->putMany($items, $seconds);
        foreach ($values as $key => $value) {
            if ($result) {
                await $this->event(
                    new KeyWritten($this->getName(), $key, $value, $seconds),
                );
            } else {
                await $this->event(
                    new KeyWriteFailed(
                        $this->getName(),
                        $key,
                        $value,
                        $seconds,
                    ),
                );
            }
        }
        return $result;
    }

    protected async function putManyForever(
        dict<string, mixed> $values,
    ): Awaitable<bool> {
        $store = $this->store;
        if (
            C\count($values) > 1 &&
            $store is \HackCompat\Cache\WritesManyForever &&
            $this->usesOwnMethod('forever')
        ) {
            $itemKeys = dict[];
            foreach ($values as $key => $value) {
                await $this->event(
                    new WritingKey($this->getName(), $key, $value),
                );
                $itemKeys[$key] = await $this->itemKey($key);
            }
            $items = dict[];
            foreach ($itemKeys as $key => $itemKey)
                $items[$itemKey] = $values[$key];
            $results = await $store->foreverMany($items);
            $result = true;
            foreach ($itemKeys as $key => $itemKey) {
                if ($results[$itemKey] ?? false) {
                    await $this->event(
                        new KeyWritten($this->getName(), $key, $values[$key]),
                    );
                } else {
                    $result = false;
                    await $this->event(
                        new KeyWriteFailed(
                            $this->getName(),
                            $key,
                            $values[$key],
                        ),
                    );
                }
            }
            return $result;
        }
        $result = true;
        foreach ($values as $key => $value) {
            if (!await $this->forever($key, $value)) $result = false;
        }
        return $result;
    }

    public function setMultiple(
        dict<string, mixed> $values,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        return $this->putMany($values, $ttl);
    }

    // Stores the item only if the key is missing. Stores with an atomic
    // add (HackCompat\Cache\AddsItems) do it in one step when there is a
    // TTL.
    public async function add(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        $seconds = null;
        if ($ttl is nonnull) {
            $seconds = $this->getSeconds($ttl);
            if ($seconds <= 0) return false;
            $store = $this->store;
            if ($store is \HackCompat\Cache\AddsItems)
                return await $store->add(
                    await $this->itemKey($key),
                    $value,
                    $seconds,
                );
        }
        if ((await $this->get($key)) is null)
            return await $this->put($key, $value, $seconds);
        return false;
    }

    public function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->store->increment($key, $value);
    }

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->store->decrement($key, $value);
    }

    public async function forever(string $key, mixed $value): Awaitable<bool> {
        await $this->event(new WritingKey($this->getName(), $key, $value));
        $result = await $this->store
            ->forever(await $this->itemKey($key), $value);
        if ($result) {
            await $this->event(new KeyWritten($this->getName(), $key, $value));
        } else {
            await $this->event(
                new KeyWriteFailed($this->getName(), $key, $value),
            );
        }
        return $result;
    }

    public async function remember<T>(
        string $key,
        ?Ttl $ttl,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<mixed> {
        return (await $this->rememberWithWarmth($key, $ttl, $callback))[0];
    }

    // remember(), also saying whether the value came from the cache.
    public async function rememberWithWarmth<T>(
        string $key,
        ?Ttl $ttl,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<(mixed, bool)> {
        $value = await $this->get($key);
        if ($value is nonnull) return tuple($value, true);
        $value = await $callback();
        await $this->put($key, $value, $ttl);
        return tuple($value, false);
    }

    public function sear<T>(
        string $key,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<mixed> {
        return $this->rememberForever($key, $callback);
    }

    public async function rememberForever<T>(
        string $key,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<mixed> {
        $value = await $this->get($key);
        if ($value is nonnull) return $value;
        $value = await $callback();
        await $this->forever($key, $value);
        return $value;
    }

    /**
     * Stale-while-revalidate: values younger than $ttl[0] seconds are
     * fresh; until $ttl[1] the stale value is returned and one refresh is
     * queued on $defer, under a lock so only one process refreshes.
     * Laravel queues the refresh on the global defer() collection; here
     * the caller passes the request's collection, and without one the
     * refresh runs before returning.
     */
    public async function flexible<T>(
        string $key,
        (int, int) $ttl,
        (function(): Awaitable<T>) $callback,
        ?shape(?'seconds' => int, ?'owner' => string) $lock = null,
        ?\Illuminate\Support\Defer\DeferredCallbackCollection $defer = null,
    ): Awaitable<mixed> {
        $createdKey = self::FLEXIBLE_CREATED_KEY_PREFIX.$key;
        $values = await $this->many(vec[$key, $createdKey]);
        $value = $values[$key] ?? null;
        $created = $values[$createdKey] ?? null;
        if ($value is null || $created is null) {
            $fresh = await $callback();
            await $this->putMany(
                dict[$key => $fresh, $createdKey => $this->currentTime()],
                $ttl[1],
            );
            return $fresh;
        }
        // Redis returns numbers as strings.
        if (
            \Hacklar\Value::integer($created) + $this->getSeconds($ttl[0]) >
                $this->currentTime()
        ) return $value;
        $refresh = async (): Awaitable<void> ==> {
            $work = async (): Awaitable<void> ==> {
                if ($created !== await $this->get($createdKey)) return;
                await $this->putMany(
                    dict[
                        $key => await $callback(),
                        $createdKey => $this->currentTime(),
                    ],
                    $ttl[1],
                );
            };
            $store = $this->store;
            if ($store is LockProvider) {
                await $store->lock(
                    'illuminate:cache:flexible:lock:'.
                    (await $this->itemKey($key)),
                    $lock['seconds'] ?? 0,
                    $lock['owner'] ?? null,
                )
                    ->get($work);
            } else {
                await $work();
            }
        };
        if ($defer is null) {
            await $refresh();
        } else {
            $defer->once(
                'illuminate:cache:flexible:'.(await $this->itemKey($key)),
                $refresh,
            );
        }
        return $value;
    }

    public async function touch(string $key, Ttl $ttl): Awaitable<bool> {
        $seconds = $this->getSeconds($ttl);
        if ($seconds <= 0) return await $this->forget($key);
        return await $this->store->touch(await $this->itemKey($key), $seconds);
    }

    // Runs $callback while holding the $key lock, waiting up to $waitFor
    // seconds for it. A $lockFor of 0 never expires.
    public function withoutOverlapping<T>(
        string $key,
        (function(): Awaitable<T>) $callback,
        int $lockFor = 0,
        int $waitFor = 10,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $owner = null,
    ): Awaitable<T> {
        return $this->lock($key, $lockFor, $owner)->block($waitFor, $callback);
    }

    // A concurrency limiter over the store's locks.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function funnel(string $name): Limiters\ConcurrencyLimiterBuilder {
        if (!($this->store is LockProvider)) {
            throw new \BadMethodCallException(
                'This cache store does not support locks.',
            );
        }
        return
            new Limiters\ConcurrencyLimiterBuilder($this, $name, $this->clock);
    }

    public async function forget(string $key): Awaitable<bool> {
        await $this->event(new ForgettingKey($this->getName(), $key));
        $result = await $this->store->forget(await $this->itemKey($key));
        if ($result) {
            await $this->event(new KeyForgotten($this->getName(), $key));
        } else {
            await $this->event(new KeyForgetFailed($this->getName(), $key));
        }
        return $result;
    }

    public function delete(string $key): Awaitable<bool> {
        return $this->forget($key);
    }

    public async function deleteMultiple(vec<string> $keys): Awaitable<bool> {
        $store = $this->store;
        if (
            $store is \HackCompat\Cache\ForgetsManyKeys &&
            $this->usesOwnMethod('forget')
        ) {
            $itemKeys = vec[];
            foreach ($keys as $key) {
                await $this->event(new ForgettingKey($this->getName(), $key));
                $itemKeys[] = await $this->itemKey($key);
            }
            $results = await $store->forgetManyKeys($itemKeys);
            $result = true;
            foreach ($keys as $index => $key) {
                if ($results[$index] ?? false) {
                    await $this->event(
                        new KeyForgotten($this->getName(), $key),
                    );
                } else {
                    $result = false;
                    await $this->event(
                        new KeyForgetFailed($this->getName(), $key),
                    );
                }
            }
            return $result;
        }
        $result = true;
        foreach ($keys as $key) {
            if (!await $this->forget($key)) $result = false;
        }
        return $result;
    }

    // Whether the method is Repository's own, not a subclass override, so
    // the bulk writes may skip the per-key method a subclass relies on.
    protected function usesOwnMethod(string $method): bool {
        return (new \ReflectionMethod($this, $method))->getDeclaringClass()
            ->getName() ===
            nameof Repository;
    }

    public async function clear(): Awaitable<bool> {
        await $this->event(new CacheFlushing($this->getName()));
        $result = await $this->store->flush();
        if ($result) {
            await $this->event(new CacheFlushed($this->getName()));
        } else {
            await $this->event(new CacheFlushFailed($this->getName()));
        }
        return $result;
    }

    // Laravel reaches the store's flush through __call, without events.
    public function flush(): Awaitable<bool> {
        return $this->store->flush();
    }

    public async function flushLocks(): Awaitable<bool> {
        $store = $this->store;
        if (!($store is CanFlushLocks)) {
            throw new \BadMethodCallException(
                'This cache store does not support flushing locks.',
            );
        }
        await $this->event(new CacheLocksFlushing($this->getName()));
        $result = await $store->flushLocks();
        if ($result) {
            await $this->event(new CacheLocksFlushed($this->getName()));
        } else {
            await $this->event(new CacheLocksFlushFailed($this->getName()));
        }
        return $result;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function tags(TagNames $names, string ...$more): TaggedCache {
        $store = $this->store;
        // Laravel reaches MemoizedStore::tags() through the same
        // method_exists check; its tagged caches are already configured.
        if ($store is MemoizedStore)
            return $store->tags(TaggableStore::tagNames($names, $more));
        if (!($store is TaggableStore)) {
            throw new \BadMethodCallException(
                'This cache store does not support tagging.',
            );
        }
        $cache = $store->tags(TaggableStore::tagNames($names, $more));
        $cache->config = $this->config;
        $cache->clock = $this->clock;
        $events = $this->events;
        if ($events is nonnull) $cache->setEventDispatcher($events);
        return $cache->setDefaultCacheTime($this->default);
    }

    // The store's key for an item.
    protected async function itemKey(string $key): Awaitable<string> {
        return $key;
    }

    // A TTL in whole seconds from now, never negative.
    protected function getSeconds(Ttl $ttl): int {
        $duration = $this->parseDateInterval($ttl);
        if ($duration is \DateTimeInterface)
            return \HH\Lib\Math\maxva(
                0,
                (int)$duration->getTimestamp() - $this->currentTime(),
            );
        return $duration > 0 ? $duration : 0;
    }

    public function getName(): ?string {
        return $this->config['store'] ?? null;
    }

    public function supportsTags(): bool {
        return $this->store is TaggableStore || $this->store is MemoizedStore;
    }

    public function supportsFlushingLocks(): bool {
        return $this->store is CanFlushLocks;
    }

    public function getDefaultCacheTime(): ?int {
        return $this->default;
    }

    public function setDefaultCacheTime(?int $seconds): this {
        $this->default = $seconds;
        return $this;
    }

    public function getStore(): Store {
        return $this->store;
    }

    public function setStore(Store $store): this {
        $this->store = $store;
        return $this;
    }

    // The store's lock, as Laravel reaches it through __call.
    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): Lock {
        $store = $this->store;
        if (!($store is LockProvider)) {
            throw new \BadMethodCallException(
                'This cache store does not support locks.',
            );
        }
        return $store->lock($name, $seconds, $owner);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function restoreLock(string $name, string $owner): Lock {
        $store = $this->store;
        if (!($store is LockProvider)) {
            throw new \BadMethodCallException(
                'This cache store does not support locks.',
            );
        }
        return $store->restoreLock($name, $owner);
    }

    public function getPrefix(): string {
        return $this->store->getPrefix();
    }

    protected async function event(RepositoryEvent $event): Awaitable<void> {
        $events = $this->events;
        if ($events is nonnull) await $events->dispatch($event);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getEventDispatcher(): ?Dispatcher<RepositoryEvent> {
        return $this->events;
    }

    public function setEventDispatcher(
        Dispatcher<RepositoryEvent> $events,
    ): void {
        $this->events = $events;
    }

    // Laravel's array access, awaited: writes use the default cache time.
    public function offsetExists(string $offset): Awaitable<bool> {
        return $this->has($offset);
    }

    public function offsetGet(string $offset): Awaitable<mixed> {
        return $this->get($offset);
    }

    public async function offsetSet(
        string $offset,
        mixed $value,
    ): Awaitable<void> {
        await $this->put($offset, $value, $this->default);
    }

    public async function offsetUnset(string $offset): Awaitable<void> {
        await $this->forget($offset);
    }

    public function __clone(): void {
        $this->store = clone $this->store;
    }
}
