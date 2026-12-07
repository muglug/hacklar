namespace Hacklar\Cache;
final class Repository implements \Hacklar\Contracts\Cache\Store {
    private vec<\Hacklar\Contracts\Cache\Store> $stores;
    public function __construct(
        \Hacklar\CacheBackend $db,
        string $table = 'lara_cache',
        vec<\Hacklar\Contracts\Cache\Store> $fallback = vec[],
    ) {
        $first = new \Hacklar\DriverCache($db, $table);
        $this->stores = \HH\Lib\Vec\concat(vec[$first], $fallback);
    }
    private async function through<T>(
        (function(\Hacklar\Contracts\Cache\Store): Awaitable<T>) $action,
    ): Awaitable<T> {
        foreach ($this->stores as $i => $store) {
            try {
                return await $action($store);
            } catch (\Exception $failure) {
                if ($i + 1 === \HH\Lib\C\count($this->stores)) throw $failure;
            }
        }
        invariant_violation('Missing cache store');
    }
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel cache reads accept a fallback. */
    public async function get(string $key, mixed $default = null): Awaitable<mixed> {
        return (await $this->through($s ==> $s->get($key))) ?? $default;
    }
    public async function put(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool> {
        return await $this->through($s ==> $s->put($key, $value, $ttl));
    }
    public function add(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool> {
        return $this->through($s ==> $s->add($key, $value, $ttl));
    }
    public async function pull(string $key): Awaitable<mixed> {
        $value = await $this->get($key);
        await $this->forget($key);
        return $value;
    }
    public function increment(
        string $key,
        int $delta = 1,
        ?int $ttl = null,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->through($s ==> $s->increment($key, $delta, $ttl));
    }
    public async function forget(string $key): Awaitable<bool> {
        return await $this->through($s ==> $s->forget($key));
    }

    public async function remember(
        string $key,
        ?int $ttl,
        (function(): Awaitable<mixed>) $load,
    ): Awaitable<mixed> {
        $value = await $this->get($key);
        if ($value is nonnull) return $value;
        $value = await $load();
        await $this->put($key, $value, $ttl);
        return $value;
    }
    public function memo(): \Hacklar\Cache\MemoizedStore {
        return new \Hacklar\Cache\MemoizedStore($this);
    }
}
