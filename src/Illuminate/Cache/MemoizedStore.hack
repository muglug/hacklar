namespace Illuminate\Cache;
final class MemoizedStore implements \Illuminate\Contracts\Cache\Store {
    private int $generation = 0;
    private dict<string, shape('id' => int, 'pending' => Awaitable<mixed>)>
        $reads = dict[];
    public function __construct(
        private \Illuminate\Contracts\Cache\Store $store,
    ) {}
    public async function get(string $key): Awaitable<mixed> {
        $read = $this->reads[$key] ?? null;
        if ($read is null) {
            $this->generation++;
            $read = shape(
                'id' => $this->generation,
                'pending' => $this->store->get($key),
            );
            $this->reads[$key] = $read;
        }
        try {
            return await $read['pending'];
        } catch (\Throwable $error) {
            $current = $this->reads[$key] ?? null;
            if (($current['id'] ?? null) === $read['id'])
                unset($this->reads[$key]);
            throw $error;
        }
    }
    public async function put(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool> {
        try {
            return await $this->store->put($key, $value, $ttl);
        } finally {
            unset($this->reads[$key]);
        }
    }
    public async function add(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool> {
        try {
            return await $this->store->add($key, $value, $ttl);
        } finally {
            unset($this->reads[$key]);
        }
    }
    public async function pull(string $key): Awaitable<mixed> {
        try {
            return await $this->store->pull($key);
        } finally {
            unset($this->reads[$key]);
        }
    }
    public async function increment(
        string $key,
        int $delta = 1,
        ?int $ttl = null,
    ): Awaitable<\Hacklar\CacheCounter> {
        try {
            return await $this->store->increment($key, $delta, $ttl);
        } finally {
            unset($this->reads[$key]);
        }
    }
    public async function forget(string $key): Awaitable<bool> {
        try {
            return await $this->store->forget($key);
        } finally {
            unset($this->reads[$key]);
        }
    }
    public async function flush(): Awaitable<bool> {
        try {
            return await $this->store->flush();
        } finally {
            $this->reads = dict[];
        }
    }
}
