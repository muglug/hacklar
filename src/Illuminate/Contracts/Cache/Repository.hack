namespace Illuminate\Contracts\Cache;

use type Illuminate\Cache\Ttl;

/**
 * Laravel's Illuminate\Contracts\Cache\Repository, with the PSR-16
 * CacheInterface methods it extends (get, set, delete, clear,
 * getMultiple, setMultiple, deleteMultiple, has) declared here, since
 * there is no PSR package. Cache I/O is async, so each method returns an
 * Awaitable, and callbacks are typed async functions.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract for application implementations. */
interface Repository {
    // Fetches a value from the cache.
    public function get(string $key, mixed $default = null): Awaitable<mixed>;

    // Persists data in the cache, with an optional TTL.
    public function set(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool>;

    // Delete an item from the cache by its unique key.
    public function delete(string $key): Awaitable<bool>;

    // Wipes clean the entire cache's keys.
    public function clear(): Awaitable<bool>;

    // Obtains multiple cache items by their unique keys.
    public function getMultiple(
        vec<string> $keys,
        mixed $default = null,
    ): Awaitable<dict<string, mixed>>;

    // Persists a set of key => value pairs in the cache, with an optional
    // TTL.
    public function setMultiple(
        dict<string, mixed> $values,
        ?Ttl $ttl = null,
    ): Awaitable<bool>;

    // Deletes multiple cache items in a single operation.
    public function deleteMultiple(vec<string> $keys): Awaitable<bool>;

    // Determines whether an item is present in the cache.
    public function has(string $key): Awaitable<bool>;

    // Retrieve an item from the cache and delete it.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function pull(string $key, mixed $default = null): Awaitable<mixed>;

    // Store an item in the cache.
    public function put(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool>;

    // Store an item in the cache if the key does not exist.
    public function add(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool>;

    // Increment the value of an item in the cache.
    public function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter>;

    // Decrement the value of an item in the cache.
    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter>;

    // Store an item in the cache indefinitely.
    public function forever(string $key, mixed $value): Awaitable<bool>;

    // Get an item from the cache, or execute the given callback and store
    // the result.
    public function remember<T>(
        string $key,
        ?Ttl $ttl,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<mixed>;

    // Get an item from the cache, or execute the given callback and store
    // the result forever.
    public function sear<T>(
        string $key,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<mixed>;

    // Get an item from the cache, or execute the given callback and store
    // the result forever.
    public function rememberForever<T>(
        string $key,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<mixed>;

    // Set the expiration of a cached item; null if the item is missing.
    public function touch(string $key, Ttl $ttl): Awaitable<bool>;

    // Remove an item from the cache.
    public function forget(string $key): Awaitable<bool>;

    // Get the cache store implementation.
    public function getStore(): Store;
}
