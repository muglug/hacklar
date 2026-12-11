namespace Illuminate\Cache;

use namespace HH\Lib\{Dict, Vec};
use type Illuminate\Contracts\Cache\LockProvider;

/**
 * Laravel's Illuminate\Cache\MemcachedStore, over HHVM's memcached
 * extension. Store methods are async like every store's here; the
 * extension's calls are synchronous. HHVM's getMulti() takes the keys and
 * flags (Laravel's "version three" signature), so there is no reflection
 * check for the older form. A frozen Hacklar\Clock may stand in for
 * Carbon's test clock when expiry timestamps are computed.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's store is extensible. */
class MemcachedStore extends TaggableStore implements LockProvider {
    use \Illuminate\Support\InteractsWithTime;

    // Create a new Memcached store.
    public function __construct(
        protected \Memcached $memcached,
        protected string $prefix = '',
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    // Retrieve an item from the cache by key.
    public async function get(string $key): Awaitable<mixed> {
        $value = $this->memcached->get($this->prefix.$key);
        return $this->memcached->getResultCode() === 0 ? $value : null;
    }

    // Retrieve multiple items from the cache by key. Items not found in
    // the cache will have a null value.
    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        $prefixedKeys = Vec\map($keys, $key ==> $this->prefix.$key);
        $values = $this->memcached
            ->getMulti($prefixedKeys, \Memcached::GET_PRESERVE_ORDER);
        if (
            $this->memcached->getResultCode() !== 0 ||
            !($values is KeyedContainer<_, _>)
        )
            return Dict\fill_keys($keys, null);
        $result = dict[];
        $ordered = vec($values);
        foreach ($keys as $index => $key)
            $result[$key] = $ordered[$index] ?? null;
        return $result;
    }

    // Store an item in the cache for a given number of seconds.
    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return $this->memcached->set(
            $this->prefix.$key,
            $value,
            $this->calculateExpiration($seconds),
        );
    }

    // Store multiple items in the cache for a given number of seconds.
    public async function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        $prefixedValues = dict[];
        foreach ($values as $key => $value)
            $prefixedValues[$this->prefix.$key] = $value;
        return $this->memcached
            ->setMulti($prefixedValues, $this->calculateExpiration($seconds));
    }

    // Store an item in the cache if the key doesn't exist.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return $this->memcached->add(
            $this->prefix.$key,
            $value,
            $this->calculateExpiration($seconds),
        );
    }

    // Increment the value of an item in the cache: the new value, or false
    // when the key is missing or not numeric.
    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $result = $this->memcached->increment($this->prefix.$key, $value);
        return $result is int ? $result : false;
    }

    // Decrement the value of an item in the cache: the new value, or false
    // when the key is missing or not numeric.
    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $result = $this->memcached->decrement($this->prefix.$key, $value);
        return $result is int ? $result : false;
    }

    // Store an item in the cache indefinitely.
    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value, 0);
    }

    // Get a lock instance.
    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): Lock {
        return new MemcachedLock(
            $this->memcached,
            $this->prefix.$name,
            $seconds,
            $owner,
            $this->clock,
        );
    }

    // Restore a lock instance using the owner identifier.
    public function restoreLock(string $name, string $owner): Lock {
        return $this->lock($name, 0, $owner);
    }

    // Adjust the expiration time of a cached item.
    public async function touch(string $key, int $seconds): Awaitable<bool> {
        return $this->memcached->touch(
            $this->getPrefix().$key,
            $this->calculateExpiration($seconds),
        );
    }

    // Remove an item from the cache.
    public async function forget(string $key): Awaitable<bool> {
        return $this->memcached->delete($this->prefix.$key);
    }

    // Remove all items from the cache.
    public async function flush(): Awaitable<bool> {
        return $this->memcached->flush();
    }

    // Get the expiration time of the key.
    protected function calculateExpiration(int $seconds): int {
        return $this->toTimestamp($seconds);
    }

    // Get the UNIX timestamp for the given number of seconds; 0 never
    // expires.
    protected function toTimestamp(int $seconds): int {
        return $seconds > 0 ? $this->availableAt($seconds) : 0;
    }

    <<__Override>>
    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    // Get the underlying Memcached connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getMemcached(): \Memcached {
        return $this->memcached;
    }

    // Get the cache key prefix.
    public function getPrefix(): string {
        return $this->prefix;
    }

    // Set the cache key prefix; null clears it.
    public function setPrefix(?string $prefix): void {
        $this->prefix = $prefix ?? '';
    }
}
