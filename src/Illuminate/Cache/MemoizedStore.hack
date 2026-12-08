namespace Illuminate\Cache;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider, Store};

/**
 * Laravel's memoizing store over a repository. A read is remembered as
 * its pending Awaitable, so concurrent reads of one key share a single
 * request; a failed read is forgotten. tags() returns a
 * MemoizedTaggedCache over the repository's tagged cache, kept per tag
 * list.
 */
final class MemoizedStore implements CanFlushLocks, LockProvider, Store {
    private int $generation = 0;
    private dict<string, shape('id' => int, 'pending' => Awaitable<mixed>)>
        $cache = dict[];
    // The memoized tagged caches, by their tag names.
    private dict<string, MemoizedTaggedCache> $taggedCaches = dict[];

    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected string $name,
        protected Repository $repository,
    ) {}

    public async function get(string $key): Awaitable<mixed> {
        $prefixedKey = $this->prefix($key);
        $read = $this->cache[$prefixedKey] ?? null;
        if ($read is null) {
            $this->generation++;
            $read = shape(
                'id' => $this->generation,
                'pending' => $this->repository->get($key),
            );
            $this->cache[$prefixedKey] = $read;
        }
        try {
            return await $read['pending'];
        } catch (\Throwable $error) {
            $current = $this->cache[$prefixedKey] ?? null;
            if (($current['id'] ?? null) === $read['id'])
                unset($this->cache[$prefixedKey]);
            throw $error;
        }
    }

    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        $missing = vec[];
        foreach ($keys as $key) {
            if (!C\contains_key($this->cache, $this->prefix($key)))
                $missing[] = $key;
        }
        if (!C\is_empty($missing)) {
            $retrieved = await $this->repository->many($missing);
            foreach ($retrieved as $key => $value) {
                $this->generation++;
                $this->cache[$this->prefix($key)] = shape(
                    'id' => $this->generation,
                    'pending' => async {
                        return $value;
                    },
                );
            }
        }
        $result = dict[];
        foreach ($keys as $key) {
            $result[$key] = await $this->get($key);
        }
        return $result;
    }

    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        unset($this->cache[$this->prefix($key)]);
        return await $this->repository->put($key, $value, $seconds);
    }

    public async function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        foreach ($values as $key => $_value) {
            unset($this->cache[$this->prefix($key)]);
        }
        return await $this->repository->putMany($values, $seconds);
    }

    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        unset($this->cache[$this->prefix($key)]);
        return await $this->repository->increment($key, $value);
    }

    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        unset($this->cache[$this->prefix($key)]);
        return await $this->repository->decrement($key, $value);
    }

    public async function forever(string $key, mixed $value): Awaitable<bool> {
        unset($this->cache[$this->prefix($key)]);
        return await $this->repository->forever($key, $value);
    }

    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): Lock {
        $store = $this->repository->getStore();
        if (!($store is LockProvider)) {
            throw new \BadMethodCallException(
                'This cache store does not support locks.',
            );
        }
        return $store->lock($name, $seconds, $owner);
    }

    public function restoreLock(string $name, string $owner): Lock {
        $store = $this->repository->getStore();
        if (!($store is LockProvider)) {
            throw new \BadMethodCallException(
                'This cache store does not support locks.',
            );
        }
        return $store->restoreLock($name, $owner);
    }

    public function flushLocks(): Awaitable<bool> {
        $store = $this->repository->getStore();
        if (!($store is CanFlushLocks)) {
            throw new \BadMethodCallException(
                'This cache store does not support flushing locks.',
            );
        }
        return $store->flushLocks();
    }

    public function hasSeparateLockStore(): bool {
        $store = $this->repository->getStore();
        return $store is CanFlushLocks && $store->hasSeparateLockStore();
    }

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        unset($this->cache[$this->prefix($key)]);
        return await $this->repository->touch($key, $seconds);
    }

    public async function forget(string $key): Awaitable<bool> {
        unset($this->cache[$this->prefix($key)]);
        return await $this->repository->forget($key);
    }

    public async function flush(): Awaitable<bool> {
        $this->cache = dict[];
        $result = await $this->repository->flush();
        $this->flushTagged();
        return $result;
    }

    // Begin executing a new tags operation.
    public function tags(TagNames $names, string ...$more): TaggedCache {
        $names = TaggableStore::tagNames($names, $more);
        $key = \serialize($names);
        $cached = $this->taggedCaches[$key] ?? null;
        if ($cached is nonnull) return $cached;
        $cache =
            new MemoizedTaggedCache($this->repository->tags($names), $this);
        $this->taggedCaches[$key] = $cache;
        return $cache;
    }

    // Remove all memoized items from the tagged caches.
    public function flushTagged(): void {
        foreach ($this->taggedCaches as $taggedCache) {
            $taggedCache->flushMemoized();
        }
    }

    public function getPrefix(): string {
        return $this->repository->getPrefix();
    }

    protected function prefix(string $key): string {
        return $this->getPrefix().$key;
    }
}
