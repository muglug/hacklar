namespace Hacklar;
case type CacheBackend = \Hacklar\Executor | \Hacklar\Redis;
case type CacheCounter = int | bool;

final class DriverCache implements \Illuminate\Contracts\Cache\Store {
    public function __construct(
        private \Hacklar\CacheBackend $db,
        private string $table = 'lara_cache',
        // SQL expiry is checked against this clock, which tests freeze; Redis
        // expires keys by its own clock.
        private ?\Hacklar\Clock $clock = null,
    ) {}

    private function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public async function put(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool> {
        if ($ttl is nonnull && $ttl <= 0) {
            return await $this->forget($key);
        }
        $encoded = $this->encode($value);
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $command = vec['SET', $db->key('cache', $key), $encoded];
            if ($ttl is nonnull)
                $command =
                    \HH\Lib\Vec\concat($command, vec['EX', (string)$ttl]);
            return await $db->command($command) === 'OK';
        }
        $ttl ??= 315360000;
        $fields = dict[
            'contents' => $encoded,
            'expires' => $this->currentTime() + $ttl,
        ];
        $row = $fields;
        $row['id'] = (\hash('sha256', $key) as string);
        await \Hacklar\Writes::insert($db, $this->table, vec[$row], $fields);
        return true;
    }

    public async function get(string $key): Awaitable<mixed> {
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $bytes = (await $db->command(vec['GET', $db->key('cache', $key)]))
                as ?string;
            return $bytes is null ? null : $this->decode($bytes);
        }
        $result = await $db->execute(
            \Hacklar\Sql::raw('SELECT contents FROM ')
                ->then(\Hacklar\Sql::identifier($this->table))
                ->then(\Hacklar\Sql::raw(' WHERE id = '))
                ->then(\Hacklar\Sql::value((\hash('sha256', $key) as string)))
                ->then(\Hacklar\Sql::raw(' AND expires > '))
                ->then(\Hacklar\Sql::value($this->currentTime())),
        );
        $bytes = ($result['rows'][0]['contents'] ?? null) as ?string;
        return $bytes is null ? null : $this->decode($bytes);
    }

    private function encode(mixed $value): string {
        if (
            $this->db is \Hacklar\Redis &&
            \is_numeric($value) &&
            \is_finite((float)$value)
        ) return (string)$value;
        $bytes = \serialize($value);
        return !($this->db is \Hacklar\Redis) &&
            $this->db->dialect() === \Hacklar\Dialect::SQLITE &&
            \HH\Lib\Str\contains($bytes, "\0")
            ? \base64_encode($bytes)
            : $bytes;
    }

    private function decode(string $bytes): mixed {
        if ($this->db is \Hacklar\Redis && \is_numeric($bytes)) return $bytes;
        if (
            !($this->db is \Hacklar\Redis) &&
            $this->db->dialect() === \Hacklar\Dialect::SQLITE &&
            !\HH\Lib\Str\contains($bytes, ':') &&
            !\HH\Lib\Str\contains($bytes, ';')
        ) $bytes = \base64_decode($bytes) as string;
        return \unserialize($bytes);
    }

    private async function locked<T>(
        string $key,
        (function(\Hacklar\DriverCache, mixed): Awaitable<T>) $action,
    ): Awaitable<T> {
        $db = $this->db;
        invariant(
            $db is \Illuminate\Database\Connection ||
                $db is \Hacklar\Transaction ||
                $db is \Hacklar\ReadWriteConnection,
            'Atomic SQL cache operation requires a transaction-capable connection',
        );
        $id = \hash('sha256', $key) as string;
        $work = async (\Hacklar\Transaction $tx) ==> {
            // Inserting an expired placeholder locks both missing and existing keys
            // without two clients racing to insert after a concurrent first read.
            await \Hacklar\Writes::insert(
                $tx,
                $this->table,
                vec[dict['id' => $id, 'contents' => '', 'expires' => 0]],
                dict['id' => $id],
            );
            $cache = new \Hacklar\DriverCache($tx, $this->table, $this->clock);
            return await $action($cache, await $cache->get($key));
        };
        if ($db is \Hacklar\Transaction) return await $db->guard($work);
        return await $db->transaction(
            $work,
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }
    public async function add(
        string $key,
        mixed $value,
        ?int $ttl = null,
    ): Awaitable<bool> {
        if ($ttl is nonnull && $ttl <= 0) return false;
        $ttl ??= 315360000;
        $encoded = $this->encode($value);
        $db = $this->db;
        if ($db is \Hacklar\Redis)
            return await $db->command(
                vec[
                    'SET',
                    $db->key('cache', $key),
                    $encoded,
                    'EX',
                    (string)$ttl,
                    'NX',
                ],
            ) ===
                'OK';
        return await $this->locked($key, async ($cache, $old) ==> {
            if ($old is nonnull) return false;
            invariant(
                $cache->db is \Hacklar\Executor,
                'Expected a SQL cache store',
            );
            $exists = await $cache->db->execute(
                \Hacklar\Sql::raw('SELECT id FROM ')
                    ->then(\Hacklar\Sql::identifier($cache->table))
                    ->then(\Hacklar\Sql::raw(' WHERE id = '))
                    ->then(\Hacklar\Sql::value(\hash('sha256', $key) as string))
                    ->then(\Hacklar\Sql::raw(' AND expires > '))
                    ->then(\Hacklar\Sql::value($this->currentTime())),
            );
            if (!\HH\Lib\C\is_empty($exists['rows'])) return false;
            await $cache->put($key, $value, $ttl);
            return true;
        });
    }
    public async function pull(string $key): Awaitable<mixed> {
        $value = await $this->get($key);
        await $this->forget($key);
        return $value;
    }
    // The supplied TTL applies when creating a counter. Incrementing a live
    // counter preserves its original expiry.
    public async function increment(
        string $key,
        int $delta = 1,
        ?int $ttl = null,
    ): Awaitable<\Hacklar\CacheCounter> {
        invariant($ttl is null || $ttl > 0, 'Expected a positive TTL');
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $lua =
                "local exists=redis.call('EXISTS',KEYS[1]); redis.call('INCRBY',KEYS[1],ARGV[1]); if exists==0 and tonumber(ARGV[2])>0 then redis.call('EXPIRE',KEYS[1],ARGV[2]) end; return redis.call('GET',KEYS[1])";
            return \Hacklar\Value::integer(await $db->command(vec[
                'EVAL',
                $lua,
                '1',
                $db->key('cache', $key),
                (string)$delta,
                (string)($ttl ?? 0),
            ]));
        }
        return await $this->locked($key, async ($cache, $old) ==> {
            if ($old is null) return false;
            $previous = \Hacklar\Value::integer($old);
            invariant(
                !($delta > 0 && $previous > \PHP_INT_MAX - $delta) &&
                    !($delta < 0 && $previous < \PHP_INT_MIN - $delta),
                'Cache counter overflow',
            );
            $next = $previous + $delta;
            $tx = $cache->db as \Hacklar\Transaction;
            await $tx->execute(
                \Hacklar\Sql::raw('UPDATE ')
                    ->then(\Hacklar\Sql::identifier($this->table))
                    ->then(\Hacklar\Sql::raw(' SET contents = '))
                    ->then(\Hacklar\Sql::value($cache->encode($next)))
                    ->then(\Hacklar\Sql::raw(' WHERE id = '))
                    ->then(
                        \Hacklar\Sql::value(\hash('sha256', $key) as string),
                    ),
            );
            return $next;
        });
    }

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->increment($key, -$value);
    }

    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        $values = dict[];
        foreach ($keys as $key)
            $values[$key] = await $this->get($key);
        return $values;
    }

    public async function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        $stored = true;
        foreach ($values as $key => $value)
            $stored = await $this->put($key, $value, $seconds) && $stored;
        return $stored;
    }

    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value);
    }

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $value = await $this->get($key);
        if ($value is null) return false;
        return await $this->put($key, $value, $seconds);
    }

    // The Redis key prefix for cache items; SQL stores key rows by hash.
    public function getPrefix(): string {
        $db = $this->db;
        return $db is \Hacklar\Redis ? $db->key('cache', '') : '';
    }

    public async function forget(string $key): Awaitable<bool> {
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            return
                await $db->command(vec['DEL', $db->key('cache', $key)]) === 1;
        }
        $result = await $db->execute(
            \Hacklar\Sql::raw('DELETE FROM ')
                ->then(\Hacklar\Sql::identifier($this->table))
                ->then(\Hacklar\Sql::raw(' WHERE id = '))
                ->then(\Hacklar\Sql::value((\hash('sha256', $key) as string))),
        );
        return $result['affected'] > 0;
    }

    // Deletes every row of the cache table. On Redis, deletes the keys under
    // this connection's cache prefix with SCAN, as Laravel's prefixed stores
    // would otherwise need FLUSHDB.
    public async function flush(): Awaitable<bool> {
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $pattern = \HH\Lib\Regex\replace(
                $db->key('cache', ''),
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
        await $db->execute(
            \Hacklar\Sql::raw('DELETE FROM ')
                ->then(\Hacklar\Sql::identifier($this->table)),
        );
        return true;
    }
}
