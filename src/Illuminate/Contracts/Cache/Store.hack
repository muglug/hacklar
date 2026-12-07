namespace Illuminate\Contracts\Cache;
interface Store {
    public function get(string $key): Awaitable<mixed>;
    public function put(
        string $key,
        mixed $value,
        ?int $seconds = null,
    ): Awaitable<bool>;
    public function add(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool>;
    public function pull(string $key): Awaitable<mixed>;
    public function increment(
        string $key,
        int $value = 1,
        ?int $ttl = null,
    ): Awaitable<\Hacklar\CacheCounter>;
    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter>;
    public function many(vec<string> $keys): Awaitable<dict<string, mixed>>;
    public function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool>;
    public function forever(string $key, mixed $value): Awaitable<bool>;
    // Extends a live item's expiry; false when the item is missing.
    public function touch(string $key, int $seconds): Awaitable<bool>;
    public function getPrefix(): string;
    public function forget(string $key): Awaitable<bool>;
    // Removes every item from the store.
    public function flush(): Awaitable<bool>;
}
