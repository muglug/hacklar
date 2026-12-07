namespace Illuminate\Cache;
final class Repository implements \Illuminate\Contracts\Cache\Store {
    use \Illuminate\Support\InteractsWithTime;
    private vec<\Illuminate\Contracts\Cache\Store> $stores;
    public function __construct(
        private \Hacklar\CacheBackend $db,
        string $table = 'lara_cache',
        vec<\Illuminate\Contracts\Cache\Store> $fallback = vec[],
        private ?\Hacklar\Clock $clock = null,
    ) {
        $first = new \Hacklar\DriverCache($db, $table, $clock);
        $this->stores = \HH\Lib\Vec\concat(vec[$first], $fallback);
    }
    private async function through<T>(
        (function(\Illuminate\Contracts\Cache\Store): Awaitable<T>) $action,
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
        int $value = 1,
        ?int $ttl = null,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->through($s ==> $s->increment($key, $value, $ttl));
    }
    public async function forget(string $key): Awaitable<bool> {
        return await $this->through($s ==> $s->forget($key));
    }

    public async function remember(
        string $key,
        ?int $ttl,
        (function(): Awaitable<mixed>) $callback,
    ): Awaitable<mixed> {
        $value = await $this->get($key);
        if ($value is nonnull) return $value;
        $value = await $callback();
        await $this->put($key, $value, $ttl);
        return $value;
    }
    // remember(), also saying whether the value came from the cache.
    public async function rememberWithWarmth(
        string $key,
        ?int $ttl,
        (function(): Awaitable<mixed>) $callback,
    ): Awaitable<(mixed, bool)> {
        $value = await $this->get($key);
        if ($value is nonnull) return tuple($value, true);
        $value = await $callback();
        await $this->put($key, $value, $ttl);
        return tuple($value, false);
    }

    public function getPrefix(): string {
        return $this->stores[0]->getPrefix();
    }

    public function getStore(): \Illuminate\Contracts\Cache\Store {
        return $this->stores[0];
    }

    // Replaces the primary store; the fallback stores stay.
    public function setStore(\Illuminate\Contracts\Cache\Store $store): this {
        $this->stores[0] = $store;
        return $this;
    }

    private ?int $defaultCacheTime = 3600;

    public function getDefaultCacheTime(): ?int {
        return $this->defaultCacheTime;
    }

    public function setDefaultCacheTime(?int $seconds): this {
        $this->defaultCacheTime = $seconds;
        return $this;
    }

    // Laravel's array access, awaited: writes use the default cache time.
    public function offsetExists(string $offset): Awaitable<bool> {
        return $this->has($offset);
    }

    public function offsetGet(string $offset): Awaitable<mixed> {
        return $this->get($offset);
    }

    public async function offsetSet(
        string $offset,
        mixed $value,
    ): Awaitable<void> {
        await $this->put($offset, $value, $this->defaultCacheTime);
    }

    public async function offsetUnset(string $offset): Awaitable<void> {
        await $this->forget($offset);
    }

    // Stale-while-revalidate: values younger than $ttl[0] seconds are
    // fresh; until $ttl[1] the stale value is returned and one refresh is
    // queued on $defer, or run before returning when there is none.
    public async function flexible(
        string $key,
        (int, int) $ttl,
        (function(): Awaitable<mixed>) $callback,
        ?\Illuminate\Support\Defer\DeferredCallbackCollection $defer = null,
    ): Awaitable<mixed> {
        $createdKey = 'illuminate:cache:flexible:created:'.$key;
        $values = await $this->many(vec[$key, $createdKey]);
        $value = $values[$key] ?? null;
        $created = $values[$createdKey] ?? null;
        $store = async (): Awaitable<mixed> ==> {
            $fresh = await $callback();
            await $this->putMany(
                dict[
                    $key => $fresh,
                    $createdKey => $this->clock?->timestamp() ?? \time(),
                ],
                $ttl[1],
            );
            return $fresh;
        };
        // Redis returns numbers as strings.
        $createdAt = $created is string && \ctype_digit($created)
            ? (int)$created
            : $created;
        if ($value is null || !($createdAt is int)) return await $store();
        if ($createdAt + $ttl[0] > ($this->clock?->timestamp() ?? \time()))
            return $value;
        $refresh = async (): Awaitable<void> ==> {
            await $store();
        };
        if ($defer is null) {
            await $refresh();
        } else {
            $defer->once('illuminate:cache:flexible:'.$key, $refresh);
        }
        return $value;
    }

    public async function has(string $key): Awaitable<bool> {
        return (await $this->get($key)) is nonnull;
    }

    public async function missing(string $key): Awaitable<bool> {
        return !await $this->has($key);
    }

    public async function many(
        vec<string> $keys,
        mixed $default = null,
    ): Awaitable<dict<string, mixed>> {
        $values = dict[];
        foreach ($keys as $key) {
            $values[$key] = await $this->get($key, $default);
        }
        return $values;
    }

    public function getMultiple(
        vec<string> $keys,
        mixed $default = null,
    ): Awaitable<dict<string, mixed>> {
        return $this->many($keys, $default);
    }

    public async function putMany(
        dict<string, mixed> $values,
        ?int $ttl = null,
    ): Awaitable<bool> {
        $stored = true;
        foreach ($values as $key => $value) {
            $stored = await $this->put($key, $value, $ttl) && $stored;
        }
        return $stored;
    }

    public function putManyForever(
        dict<string, mixed> $values,
    ): Awaitable<bool> {
        return $this->putMany($values);
    }

    public function setMultiple(
        dict<string, mixed> $values,
        ?int $ttl = null,
    ): Awaitable<bool> {
        return $this->putMany($values, $ttl);
    }

    public function set(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool> {
        return $this->put($key, $value, $ttl);
    }

    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value);
    }

    // Flushes the first store that answers, as other operations fail over.
    public function flush(): Awaitable<bool> {
        return $this->through($s ==> $s->flush());
    }

    public function clear(): Awaitable<bool> {
        return $this->flush();
    }

    public function delete(string $key): Awaitable<bool> {
        return $this->forget($key);
    }

    public async function deleteMultiple(vec<string> $keys): Awaitable<bool> {
        $deleted = true;
        foreach ($keys as $key) {
            $deleted = await $this->forget($key) && $deleted;
        }
        return $deleted;
    }

    public function decrement(
        string $key,
        int $value = 1,
        ?int $ttl = null,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->increment($key, -$value, $ttl);
    }

    public async function touch(
        string $key,
        ?int $ttl = null,
    ): Awaitable<bool> {
        $value = await $this->get($key);
        if ($value is null) return false;
        return await $this->put($key, $value, $ttl);
    }

    public function rememberForever(
        string $key,
        (function(): Awaitable<mixed>) $callback,
    ): Awaitable<mixed> {
        return $this->remember($key, null, $callback);
    }

    public function sear(
        string $key,
        (function(): Awaitable<mixed>) $callback,
    ): Awaitable<mixed> {
        return $this->rememberForever($key, $callback);
    }

    public async function string(
        string $key,
        ?string $default = null,
    ): Awaitable<string> {
        $value = await $this->get($key, $default);
        if (!($value is string)) {
            throw new \InvalidArgumentException(
                'Cache value for key ['.$key.'] must be a string.',
            );
        }
        return $value;
    }

    public async function integer(
        string $key,
        ?int $default = null,
    ): Awaitable<int> {
        $value = await $this->get($key, $default);
        if ($value is int) return $value;
        if (
            $value is string && \HH\Lib\Regex\matches($value, re'/^-?[0-9]+$/D')
        ) {
            return (int)$value;
        }
        throw new \InvalidArgumentException(
            'Cache value for key ['.$key.'] must be an integer.',
        );
    }

    public async function float(
        string $key,
        ?float $default = null,
    ): Awaitable<float> {
        $value = await $this->get($key, $default);
        if ($value is float) return $value;
        if ($value is int) return (float)$value;
        if ($value is string && \is_numeric($value)) return (float)$value;
        throw new \InvalidArgumentException(
            'Cache value for key ['.$key.'] must be a float.',
        );
    }

    public async function boolean(
        string $key,
        ?bool $default = null,
    ): Awaitable<bool> {
        $value = await $this->get($key, $default);
        if (!($value is bool)) {
            throw new \InvalidArgumentException(
                'Cache value for key ['.$key.'] must be a boolean.',
            );
        }
        return $value;
    }

    public async function array(
        string $key,
        ?dict<arraykey, mixed> $default = null,
    ): Awaitable<dict<arraykey, mixed>> {
        $value = await $this->get($key, $default);
        if ($value is dict<_, _>) return $value;
        if ($value is vec<_>) return dict($value);
        throw new \InvalidArgumentException(
            'Cache value for key ['.$key.'] must be an array.',
        );
    }

    private function lockBackend(): \Hacklar\LockBackend {
        $db = $this->db;
        if ($db is \Illuminate\Database\Connection || $db is \Hacklar\Redis)
            return $db;
        throw new \LogicException('This cache store does not support locks');
    }

    public function supportsFlushingLocks(): bool {
        return true;
    }

    // Removes every lock, held or expired.
    public async function flushLocks(): Awaitable<bool> {
        $db = $this->lockBackend();
        if ($db is \Hacklar\Redis) {
            $pattern = \HH\Lib\Regex\replace(
                $db->key('lock', ''),
                re'/([*?\[\]\\\\])/',
                '\\\\\\1',
            ).
                '*';
            $cursor = '0';
            do {
                $reply = await $db->request(
                    vec['SCAN', $cursor, 'MATCH', $pattern, 'COUNT', '1000'],
                );
                invariant(
                    $reply is vec<_> && \HH\Lib\C\count($reply) === 2,
                    'Unexpected SCAN reply',
                );
                $cursor = (string)$reply[0];
                $keys = $reply[1];
                invariant($keys is vec<_>, 'Unexpected SCAN keys');
                $names = \HH\Lib\Vec\map($keys, $key ==> (string)$key);
                if (!\HH\Lib\C\is_empty($names))
                    await $db->command(\HH\Lib\Vec\concat(vec['DEL'], $names));
            } while ($cursor !== '0');
            return true;
        }
        await $db->execute(\Hacklar\Sql::raw('DELETE FROM lara_locks'));
        return true;
    }

    public function supportsTags(): bool {
        return false;
    }

    /**
     * Runs $callback while holding the $key lock, waiting up to $waitFor
     * seconds for it. Laravel's $lockFor of 0 never expires; locks here
     * always expire, so 0 holds the lock for a day.
     */
    public async function withoutOverlapping<T>(
        string $key,
        (function(): Awaitable<T>) $callback,
        int $lockFor = 0,
        int $waitFor = 10,
    ): Awaitable<T> {
        return await (
            new Lock(
                $this->lockBackend(),
                $key,
                $lockFor > 0 ? $lockFor : 86400,
            )
        )->block($waitFor, $callback);
    }

    public function memo(): \Illuminate\Cache\MemoizedStore {
        return new \Illuminate\Cache\MemoizedStore($this);
    }
}
