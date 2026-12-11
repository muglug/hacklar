namespace Illuminate\Cache;

use namespace HH\Lib\C;

/**
 * Laravel's Illuminate\Cache\MemoizedTaggedCache: a tagged cache that
 * remembers each value it reads for its lifetime, and forgets a key when
 * it is written. Laravel's __call forwarding to the wrapped tagged cache
 * is not ported; the inherited Repository methods run against the same
 * store and tags.
 */
final class MemoizedTaggedCache extends TaggedCache {
    // The memoized cache values.
    protected dict<string, mixed> $cache = dict[];

    // Create a new memoized tagged cache.
    public function __construct(
        protected TaggedCache $taggedCache,
        protected MemoizedStore $memoizedStore,
    ) {
        parent::__construct($taggedCache->getStore(), $taggedCache->getTags());
        $name = $taggedCache->getName();
        $this->config = $name is null ? shape() : shape('store' => $name);
        $this->default = $taggedCache->getDefaultCacheTime();
        $events = $taggedCache->getEventDispatcher();
        if ($events is nonnull) $this->setEventDispatcher($events);
    }

    // Retrieve an item from the cache by key.
    <<__Override>>
    public async function get(
        string $key,
        mixed $default = null,
    ): Awaitable<mixed> {
        $prefixedKey = await $this->itemKey($key);
        if (!C\contains_key($this->cache, $prefixedKey))
            $this->cache[$prefixedKey] = await $this->taggedCache->get($key);
        return $this->cache[$prefixedKey] ?? $default;
    }

    // Retrieve multiple items from the cache by key.
    <<__Override>>
    public async function many(
        ManyKeys $defaults,
    ): Awaitable<dict<string, mixed>> {
        if ($defaults is vec<_>) {
            $keys = $defaults;
            $defaults = dict[];
            foreach ($keys as $key)
                $defaults[$key] = null;
        }
        $memoized = dict[];
        $missing = vec[];
        foreach ($defaults as $key => $_default) {
            $prefixedKey = await $this->itemKey($key);
            if (C\contains_key($this->cache, $prefixedKey))
                $memoized[$key] = $this->cache[$prefixedKey];
            else
                $missing[] = $key;
        }
        if (!C\is_empty($missing)) {
            $retrieved = await $this->taggedCache->many($missing);
            foreach ($retrieved as $key => $value) {
                $itemKey = await $this->itemKey($key);
                $this->cache[$itemKey] = $value;
                $memoized[$key] = $value;
            }
        }
        $result = dict[];
        foreach ($defaults as $key => $default) {
            $result[$key] = $memoized[$key] ?? $default;
        }
        return $result;
    }

    // Store an item in the cache.
    <<__Override>>
    public async function put(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        $itemKey = await $this->itemKey($key);
        unset($this->cache[$itemKey]);
        return await $this->taggedCache->put($key, $value, $ttl);
    }

    // Store multiple items in the cache for a given number of seconds.
    <<__Override>>
    public async function putMany(
        dict<string, mixed> $values,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        foreach ($values as $key => $_value) {
            $itemKey = await $this->itemKey($key);
            unset($this->cache[$itemKey]);
        }
        return await $this->taggedCache->putMany($values, $ttl);
    }

    // Store an item in the cache if the key does not exist.
    <<__Override>>
    public async function add(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        $itemKey = await $this->itemKey($key);
        unset($this->cache[$itemKey]);
        return await $this->taggedCache->add($key, $value, $ttl);
    }

    // Increment the value of an item in the cache.
    <<__Override>>
    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $itemKey = await $this->itemKey($key);
        unset($this->cache[$itemKey]);
        return await $this->taggedCache->increment($key, $value);
    }

    // Decrement the value of an item in the cache.
    <<__Override>>
    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $itemKey = await $this->itemKey($key);
        unset($this->cache[$itemKey]);
        return await $this->taggedCache->decrement($key, $value);
    }

    // Store an item in the cache indefinitely.
    <<__Override>>
    public async function forever(string $key, mixed $value): Awaitable<bool> {
        $itemKey = await $this->itemKey($key);
        unset($this->cache[$itemKey]);
        return await $this->taggedCache->forever($key, $value);
    }

    // Set the expiration of a cached item.
    <<__Override>>
    public async function touch(string $key, Ttl $ttl): Awaitable<bool> {
        $itemKey = await $this->itemKey($key);
        unset($this->cache[$itemKey]);
        return await $this->taggedCache->touch($key, $ttl);
    }

    // Remove an item from the cache.
    <<__Override>>
    public async function forget(string $key): Awaitable<bool> {
        $itemKey = await $this->itemKey($key);
        unset($this->cache[$itemKey]);
        return await $this->taggedCache->forget($key);
    }

    // Remove all items from the cache.
    <<__Override>>
    public async function flush(): Awaitable<bool> {
        $this->memoizedStore->flushTagged();
        return await $this->taggedCache->flush();
    }

    // Remove all items from the memoized store.
    <<__Override>>
    public async function clear(): Awaitable<bool> {
        return await $this->memoizedStore->flush();
    }

    // Remove all memoized items from the cache.
    public function flushMemoized(): void {
        $this->cache = dict[];
    }

    // Get the memoized key for the given key.
    <<__Override>>
    protected async function itemKey(string $key): Awaitable<string> {
        return await $this->taggedItemKey($this->getPrefix().$key);
    }
}
