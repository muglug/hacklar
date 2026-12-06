namespace Lara;
case type CacheBackend = \Lara\Executor | \Lara\Redis;
case type CacheCounter = int | bool;

final class DriverCache implements \Illuminate\Contracts\Cache\Store {
    public function __construct(
        private \Lara\CacheBackend $db,
        private string $table = 'lara_cache',
    ) {}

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
        if ($db is \Lara\Redis) {
            $command = vec['SET', $db->key('cache', $key), $encoded];
            if ($ttl is nonnull)
                $command =
                    \HH\Lib\Vec\concat($command, vec['EX', (string)$ttl]);
            return await $db->command($command) === 'OK';
        }
        $ttl ??= 315360000;
        $fields = dict['contents' => $encoded, 'expires' => \time() + $ttl];
        $row = $fields;
        $row['id'] = (\hash('sha256', $key) as string);
        await \Lara\Writes::insert($db, $this->table, vec[$row], $fields);
        return true;
    }

    public async function get(string $key): Awaitable<mixed> {
        $db = $this->db;
        if ($db is \Lara\Redis) {
            $bytes = (await $db->command(vec['GET', $db->key('cache', $key)]))
                as ?string;
            return $bytes is null ? null : $this->decode($bytes);
        }
        $result = await $db->execute(
            \Lara\Sql::raw('SELECT contents FROM ')
                ->then(\Lara\Sql::identifier($this->table))
                ->then(\Lara\Sql::raw(' WHERE id = '))
                ->then(\Lara\Sql::value((\hash('sha256', $key) as string)))
                ->then(\Lara\Sql::raw(' AND expires > '))
                ->then(\Lara\Sql::value(\time())),
        );
        $bytes = ($result['rows'][0]['contents'] ?? null) as ?string;
        return $bytes is null ? null : $this->decode($bytes);
    }

    private function encode(mixed $value): string {
        if (
            $this->db is \Lara\Redis &&
            \is_numeric($value) &&
            \is_finite((float)$value)
        ) return (string)$value;
        $bytes = \serialize($value);
        return !($this->db is \Lara\Redis) &&
            $this->db->dialect() === \Lara\Dialect::SQLITE &&
            \HH\Lib\Str\contains($bytes, "\0")
            ? \base64_encode($bytes)
            : $bytes;
    }

    private function decode(string $bytes): mixed {
        if ($this->db is \Lara\Redis && \is_numeric($bytes)) return $bytes;
        if (
            !($this->db is \Lara\Redis) &&
            $this->db->dialect() === \Lara\Dialect::SQLITE &&
            !\HH\Lib\Str\contains($bytes, ':') &&
            !\HH\Lib\Str\contains($bytes, ';')
        ) $bytes = \base64_decode($bytes) as string;
        return \unserialize($bytes);
    }

    private async function locked<T>(
        string $key,
        (function(\Lara\DriverCache, mixed): Awaitable<T>) $action,
    ): Awaitable<T> {
        $db = $this->db;
        invariant(
            $db is \Illuminate\Database\Connection ||
                $db is \Lara\Transaction ||
                $db is \Lara\ReadWriteConnection,
            'Atomic SQL cache operation requires a transaction-capable connection',
        );
        $id = \hash('sha256', $key) as string;
        $work = async (\Lara\Transaction $tx) ==> {
            // Inserting an expired placeholder locks both missing and existing keys
            // without two clients racing to insert after a concurrent first read.
            await \Lara\Writes::insert(
                $tx,
                $this->table,
                vec[dict['id' => $id, 'contents' => '', 'expires' => 0]],
                dict['id' => $id],
            );
            $cache = new \Lara\DriverCache($tx, $this->table);
            return await $action($cache, await $cache->get($key));
        };
        if ($db is \Lara\Transaction) return await $db->guard($work);
        return await $db->transaction(
            $work,
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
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
        if ($db is \Lara\Redis)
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
                $cache->db is \Lara\Executor,
                'Expected a SQL cache store',
            );
            $exists = await $cache->db->execute(
                \Lara\Sql::raw('SELECT id FROM ')
                    ->then(\Lara\Sql::identifier($cache->table))
                    ->then(\Lara\Sql::raw(' WHERE id = '))
                    ->then(\Lara\Sql::value(\hash('sha256', $key) as string))
                    ->then(\Lara\Sql::raw(' AND expires > '))
                    ->then(\Lara\Sql::value(\time())),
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
    ): Awaitable<\Lara\CacheCounter> {
        invariant($ttl is null || $ttl > 0, 'Expected a positive TTL');
        $db = $this->db;
        if ($db is \Lara\Redis) {
            $lua =
                "local exists=redis.call('EXISTS',KEYS[1]); redis.call('INCRBY',KEYS[1],ARGV[1]); if exists==0 and tonumber(ARGV[2])>0 then redis.call('EXPIRE',KEYS[1],ARGV[2]) end; return redis.call('GET',KEYS[1])";
            return \Lara\Value::integer(await $db->command(vec[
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
            $previous = \Lara\Value::integer($old);
            invariant(
                !($delta > 0 && $previous > \PHP_INT_MAX - $delta) &&
                    !($delta < 0 && $previous < \PHP_INT_MIN - $delta),
                'Cache counter overflow',
            );
            $next = $previous + $delta;
            $tx = $cache->db as \Lara\Transaction;
            await $tx->execute(
                \Lara\Sql::raw('UPDATE ')
                    ->then(\Lara\Sql::identifier($this->table))
                    ->then(\Lara\Sql::raw(' SET contents = '))
                    ->then(\Lara\Sql::value($cache->encode($next)))
                    ->then(\Lara\Sql::raw(' WHERE id = '))
                    ->then(\Lara\Sql::value(\hash('sha256', $key) as string)),
            );
            return $next;
        });
    }

    public async function forget(string $key): Awaitable<bool> {
        $db = $this->db;
        if ($db is \Lara\Redis) {
            return
                await $db->command(vec['DEL', $db->key('cache', $key)]) === 1;
        }
        $result = await $db->execute(
            \Lara\Sql::raw('DELETE FROM ')
                ->then(\Lara\Sql::identifier($this->table))
                ->then(\Lara\Sql::raw(' WHERE id = '))
                ->then(\Lara\Sql::value((\hash('sha256', $key) as string))),
        );
        return $result['affected'] > 0;
    }
}
