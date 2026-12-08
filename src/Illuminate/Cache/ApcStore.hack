namespace Illuminate\Cache;

use type Illuminate\Contracts\Cache\LockProvider;

/**
 * Laravel's Illuminate\Cache\ApcStore, over HHVM's built-in APC (see
 * ApcWrapper). Store methods are async like every store's here; APC
 * itself is synchronous. Locks are cache items (HasCacheLock), which
 * Laravel's ApcStore reaches through Repository::lock().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's store is extensible. */
class ApcStore extends TaggableStore implements LockProvider {
    use RetrievesMultipleKeys;
    use HasCacheLock;

    // Create a new APC store.
    public function __construct(
        protected ApcWrapper $apc,
        protected string $prefix = '',
    ) {}

    // Retrieve an item from the cache by key.
    public async function get(string $key): Awaitable<mixed> {
        return $this->apc->get($this->prefix.$key);
    }

    // Store an item in the cache for a given number of seconds.
    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return $this->apc->put($this->prefix.$key, $value, $seconds);
    }

    // Increment the value of an item in the cache.
    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->apc->increment($this->prefix.$key, $value);
    }

    // Decrement the value of an item in the cache.
    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->apc->decrement($this->prefix.$key, $value);
    }

    // Store an item in the cache indefinitely.
    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value, 0);
    }

    // Adjust the expiration time of a cached item.
    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $key = $this->getPrefix().$key;
        $value = $this->apc->get($key);
        if ($value is null) return false;
        return $this->apc->put($key, $value, $seconds);
    }

    // Remove an item from the cache.
    public async function forget(string $key): Awaitable<bool> {
        return $this->apc->delete($this->prefix.$key);
    }

    // Remove all items from the cache.
    public async function flush(): Awaitable<bool> {
        return $this->apc->flush();
    }

    // Get the cache key prefix.
    public function getPrefix(): string {
        return $this->prefix;
    }

    // Set the cache key prefix.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setPrefix(string $prefix): void {
        $this->prefix = $prefix;
    }
}
