namespace Illuminate\Cache;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Hacklar\{Dialect, Executor, Sql};
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};

/**
 * Laravel's database store, in a table with Laravel's `key`, `value` and
 * `expiration` columns, keyed by the prefixed key. The connection may be a
 * transaction, so a cache write can join the caller's unit of work.
 */
final class DatabaseStore
    implements
        \HackCompat\Cache\AddsItems,
        \HackCompat\Cache\ForgetsManyKeys,
        \HackCompat\Cache\WritesManyForever,
        CanFlushLocks,
        LockProvider {
    use \Illuminate\Support\InteractsWithTime;

    protected ?Executor $lockConnection = null;

    public function __construct(
        protected Executor $connection,
        protected string $table,
        protected string $prefix = '',
        protected string $lockTable = 'cache_locks',
        protected ?(int, int) $lockLottery = tuple(2, 100),
        protected int $defaultLockTimeoutInSeconds = 86400,
        // Expiry is checked against this clock, which tests freeze.
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public async function get(string $key): Awaitable<mixed> {
        return (await $this->many(vec[$key]))[$key] ?? null;
    }

    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        if (C\is_empty($keys)) return dict[];
        $results = Dict\fill_keys($keys, null);
        $ids = Dict\pull($keys, $key ==> $key, $key ==> $this->id($key));
        $rows = (
            await $this->connection->execute(
                Sql::raw('SELECT ')->then(Sql::identifier('key'))
                    ->then(Sql::raw(', value, expiration FROM '))
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then(Sql::inList('key', Vec\keys($ids))),
            )
        )['rows'];
        $currentTime = $this->currentTime();
        $values = dict[];
        $expired = vec[];
        foreach ($rows as $row) {
            $id = (string)($row['key'] ?? '');
            $key = $ids[$id] ?? null;
            if ($key is null) continue;
            if (
                \Hacklar\Value::integer($row['expiration'] ?? 0) > $currentTime
            ) {
                $values[$key] = (string)($row['value'] ?? '');
            } else {
                $expired[] = $key;
            }
        }
        if (!C\is_empty($expired)) await $this->forgetManyIfExpired($expired);
        foreach ($values as $key => $contents) {
            $results[$key] = $this->unserialize($contents);
        }
        return $results;
    }

    public function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return $this->putMany(dict[$key => $value], $seconds);
    }

    public async function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        $expiration = $this->getTime() + $seconds;
        $rows = vec[];
        foreach ($values as $key => $value) {
            $rows[] = dict[
                'key' => $this->id($key),
                'value' => $this->serialize($value),
                'expiration' => $expiration,
            ];
        }
        if (C\is_empty($rows)) return false;
        await \Hacklar\Writes::upsert(
            $this->connection,
            $this->table,
            $rows,
            vec['key'],
            vec['value', 'expiration'],
        );
        return true;
    }

    public async function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        if ((await $this->get($key)) is nonnull) return false;
        $row = Sql::join(
            vec[
                Sql::value($this->id($key)),
                Sql::value($this->serialize($value)),
                Sql::value($this->getTime() + $seconds),
            ],
            Sql::raw(', '),
        )->parens();
        $mysql = $this->connection->dialect() === Dialect::MYSQL;
        $result = await $this->connection->execute(
            (
                $mysql
                    ? Sql::raw('INSERT IGNORE INTO ')
                    : Sql::raw('INSERT INTO ')
            )
                ->then(Sql::identifier($this->table))
                ->then(
                    Sql::raw(' (')->then(Sql::identifier('key'))
                        ->then(Sql::raw(', value, expiration) VALUES ')),
                )
                ->then($row)
                ->then(
                    $mysql
                        ? Sql::raw('')
                        : Sql::raw(' ON CONFLICT(')
                            ->then(Sql::identifier('key'))
                            ->then(Sql::raw(') DO NOTHING')),
                ),
        );
        return $result['affected'] > 0;
    }

    public function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->incrementOrDecrement($key, $value);
    }

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->incrementOrDecrement($key, -$value);
    }

    // Adds $delta to a numeric item inside a transaction that locks its
    // row; false when the item is missing or not numeric.
    protected async function incrementOrDecrement(
        string $key,
        int $delta,
    ): Awaitable<\Hacklar\CacheCounter> {
        $id = $this->id($key);
        $work = async (
            \Hacklar\Transaction $tx,
        ): Awaitable<\Hacklar\CacheCounter> ==> {
            $select = Sql::raw('SELECT value FROM ')
                ->then(Sql::identifier($this->table))
                ->then(
                    Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                        ->then(Sql::raw(' = ')),
                )
                ->then(Sql::value($id));
            if ($tx->dialect() === Dialect::MYSQL)
                $select = $select->then(Sql::raw(' FOR UPDATE'));
            $row = (await $tx->execute($select))['rows'][0] ?? null;
            if ($row is null) return false;
            $current = $this->unserialize((string)($row['value'] ?? ''));
            $new = ArrayStore::toInteger($current) + $delta;
            if (!\is_numeric($current)) return false;
            await $tx->execute(
                Sql::raw('UPDATE ')
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' SET value = '))
                    ->then(Sql::value($this->serialize($new)))
                    ->then(
                        Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                            ->then(Sql::raw(' = ')),
                    )
                    ->then(Sql::value($id)),
            );
            return $new;
        };
        $db = $this->connection;
        if ($db is \Hacklar\Transaction) return await $db->guard($work);
        invariant(
            $db is \Illuminate\Database\Connection ||
                $db is \Hacklar\ReadWriteConnection,
            'Atomic cache increments need a transaction-capable connection',
        );
        return await $db->transaction(
            $work,
            1,
            $db->dialect() === Dialect::SQLITE,
        );
    }

    protected function getTime(): int {
        return $this->currentTime();
    }

    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value, 315360000);
    }

    // Laravel's foreverMany: one upsert per chunk of 250, which keeps each
    // query under the bound parameter limits.
    public async function foreverMany(
        dict<string, mixed> $values,
    ): Awaitable<dict<string, bool>> {
        $results = dict[];
        foreach (Dict\chunk($values, 250) as $chunk) {
            $ok = await $this->putMany($chunk, 315360000);
            foreach ($chunk as $key => $_)
                $results[$key] = $ok;
        }
        return $results;
    }

    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): DatabaseLock {
        return new DatabaseLock(
            $this->lockConnection ?? $this->connection,
            $this->lockTable,
            $this->prefix.$name,
            $seconds,
            $owner,
            $this->lockLottery,
            $this->defaultLockTimeoutInSeconds,
            $this->clock,
        );
    }

    public function restoreLock(string $name, string $owner): DatabaseLock {
        return $this->lock($name, 0, $owner);
    }

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $now = $this->getTime();
        $result = await $this->connection->execute(
            Sql::raw('UPDATE ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' SET expiration = '))
                ->then(Sql::value($now + $seconds))
                ->then(
                    Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                        ->then(Sql::raw(' = ')),
                )
                ->then(Sql::value($this->id($key)))
                ->then(Sql::raw(' AND expiration > '))
                ->then(Sql::value($now)),
        );
        if ($result['affected'] > 0) return true;
        // MySQL counts changed rows, so a live item whose expiry was
        // already this value reports none.
        if ($this->connection->dialect() !== Dialect::MYSQL) return false;
        return (await $this->get($key)) is nonnull;
    }

    public function forget(string $key): Awaitable<bool> {
        return $this->forgetMany(vec[$key]);
    }

    // Laravel's forgetManyKeys: one DELETE per chunk of 250 distinct keys.
    public async function forgetManyKeys(
        vec<string> $keys,
    ): Awaitable<vec<bool>> {
        foreach (Vec\chunk(Vec\unique($keys), 250) as $chunk)
            await $this->forgetMany($chunk);
        return Vec\fill(C\count($keys), true);
    }

    // Deletes the item if it has expired.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function forgetIfExpired(string $key): Awaitable<bool> {
        return $this->forgetManyIfExpired(vec[$key]);
    }

    protected async function forgetMany(vec<string> $keys): Awaitable<bool> {
        await $this->connection->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE '))
                ->then(Sql::inList('key', $this->idsWithFlexible($keys))),
        );
        return true;
    }

    protected async function forgetManyIfExpired(
        vec<string> $keys,
    ): Awaitable<bool> {
        await $this->connection->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE '))
                ->then(Sql::inList('key', $this->idsWithFlexible($keys)))
                ->then(Sql::raw(' AND expiration <= '))
                ->then(Sql::value($this->getTime())),
        );
        return true;
    }

    public async function flush(): Awaitable<bool> {
        await $this->connection->execute(
            Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table)),
        );
        return true;
    }

    public async function flushLocks(): Awaitable<bool> {
        if (!$this->hasSeparateLockStore()) {
            throw new \RuntimeException(
                'Flushing locks is only supported when the lock store is separate from the cache store.',
            );
        }
        await ($this->lockConnection ?? $this->connection)->execute(
            Sql::raw('DELETE FROM ')->then(Sql::identifier($this->lockTable)),
        );
        return true;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnection(): Executor {
        return $this->connection;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setConnection(Executor $connection): this {
        $this->connection = $connection;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getLockConnection(): ?Executor {
        return $this->lockConnection;
    }

    public function setLockConnection(Executor $connection): this {
        $this->lockConnection = $connection;
        return $this;
    }

    public function getPrefix(): string {
        return $this->prefix;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setPrefix(string $prefix): void {
        $this->prefix = $prefix;
    }

    protected function serialize(mixed $value): string {
        $result = \serialize($value);
        if (
            $this->connection->dialect() === Dialect::SQLITE &&
            Str\contains($result, "\0")
        ) {
            $result = \base64_encode($result);
        }
        return $result;
    }

    protected function unserialize(string $value): mixed {
        if (
            $this->connection->dialect() === Dialect::SQLITE &&
            !Str\contains($value, ':') &&
            !Str\contains($value, ';')
        ) {
            $value = \base64_decode($value) as string;
        }
        return \unserialize($value);
    }

    public function hasSeparateLockStore(): bool {
        return $this->lockTable !== $this->table;
    }

    // The stored key: the prefixed key.
    private function id(string $key): string {
        return $this->prefix.$key;
    }

    private function idsWithFlexible(
        vec<string> $keys,
    ): vec<\HackCompat\Scalar> {
        $ids = vec[];
        foreach ($keys as $key) {
            $ids[] = $this->id($key);
            $ids[] = $this->id(Repository::FLEXIBLE_CREATED_KEY_PREFIX.$key);
        }
        return $ids;
    }
}
