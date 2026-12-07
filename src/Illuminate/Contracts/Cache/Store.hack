namespace Illuminate\Contracts\Cache;

/**
 * Laravel's cache store contract. SQL and Redis I/O is asynchronous here,
 * so every operation returns an Awaitable. Keys are strings; Laravel's
 * enum keys are resolved by the caller.
 */
interface Store {
    // The item, or null when it is missing or expired.
    public function get(string $key): Awaitable<mixed>;

    // Each key's item, null when missing, in the order given.
    public function many(vec<string> $keys): Awaitable<dict<string, mixed>>;

    public function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool>;

    public function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool>;

    // The new value, or false when the store cannot increment the item.
    public function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter>;

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter>;

    public function forever(string $key, mixed $value): Awaitable<bool>;

    // Extends a live item's expiry; false when the item is missing.
    public function touch(string $key, int $seconds): Awaitable<bool>;

    public function forget(string $key): Awaitable<bool>;

    // Removes every item from the store.
    public function flush(): Awaitable<bool>;

    public function getPrefix(): string;
}
