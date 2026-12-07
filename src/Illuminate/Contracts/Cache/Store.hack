namespace Illuminate\Contracts\Cache;
interface Store {
    public function get(string $key): Awaitable<mixed>;
    public function put(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool>;
    public function add(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool>;
    public function pull(string $key): Awaitable<mixed>;
    public function increment(
        string $key,
        int $delta = 1,
        ?int $ttl = null,
    ): Awaitable<\Hacklar\CacheCounter>;
    public function forget(string $key): Awaitable<bool>;
    // Removes every item from the store.
    public function flush(): Awaitable<bool>;
}
