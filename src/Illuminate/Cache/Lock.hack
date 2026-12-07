namespace Illuminate\Cache;

use namespace HH\Lib\{Math, SecureRandom};
use type Illuminate\Contracts\Cache\LockTimeoutException;

final class Lock {
    use \Illuminate\Support\InteractsWithTime;
    private string $id;
    protected string $owner;
    protected int $sleepMilliseconds = 250;

    // A lock on $name held for $seconds once acquired. Without an owner a
    // random token is generated; pass the stored owner to restore a lock
    // another process acquired.
    public function __construct(
        private \Hacklar\LockBackend $db,
        protected string $name,
        protected int $seconds,
        ?string $owner = null,
    ) {
        $this->id = $db is \Hacklar\Redis
            ? $db->key('lock', $name)
            : \hash('sha256', $name) as string;
        $this->owner = $owner ?? SecureRandom\string(48, '0123456789abcdef');
    }

    public async function acquire(): Awaitable<bool> {
        $ttl = $this->seconds;
        invariant($ttl > 0, 'Expected positive lock duration');
        $db = $this->db;
        $id = $this->id;
        $owner = $this->owner;
        if ($db is \Hacklar\Redis) {
            $reply = await $db->command(
                vec['SET', $id, $owner, 'NX', 'EX', (string)$ttl],
            );
            return $reply === 'OK';
        }
        return await $db->transaction(
            async $tx ==> {
                await $tx->execute(
                    \Hacklar\Sql::raw(
                        'INSERT INTO lara_locks (id,expires) VALUES (',
                    )
                        ->then(\Hacklar\Sql::value($id))
                        ->then(\Hacklar\Sql::raw(',0)'))
                        ->then(
                            $tx->dialect() === \Hacklar\Dialect::MYSQL
                                ? \Hacklar\Sql::raw(
                                    ' ON DUPLICATE KEY UPDATE id=id',
                                )
                                : \Hacklar\Sql::raw(
                                    ' ON CONFLICT(id) DO NOTHING',
                                ),
                        ),
                );
                $now = \time();
                $claim = await $tx->execute(
                    \Hacklar\Sql::raw('UPDATE lara_locks SET owner = ')
                        ->then(\Hacklar\Sql::value($owner))
                        ->then(\Hacklar\Sql::raw(', expires = '))
                        ->then(\Hacklar\Sql::value($now + $ttl))
                        ->then(\Hacklar\Sql::raw(' WHERE id = '))
                        ->then(\Hacklar\Sql::value($id))
                        ->then(\Hacklar\Sql::raw(' AND expires <= '))
                        ->then(\Hacklar\Sql::value($now)),
                );
                return $claim['affected'] === 1;
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    // Runs $callback if the lock is free, releasing it afterwards. Returns
    // null without running it when another owner holds the lock; use
    // acquire() to take the lock without a callback.
    public async function get<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<?T> {
        if (!await $this->acquire()) return null;
        try {
            return await $callback();
        } finally {
            await $this->release();
        }
    }

    // Waits up to $seconds for the lock, then runs $callback and releases
    // it. Throws LockTimeoutException if the lock stays held.
    public async function block<T>(
        int $seconds,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $sleepMilliseconds = $this->sleepMilliseconds;
        invariant(
            $seconds >= 0 &&
                $seconds <= Math\int_div(\PHP_INT_MAX, 1000000000) &&
                $sleepMilliseconds > 0 &&
                $sleepMilliseconds <= Math\int_div(\PHP_INT_MAX, 1000000),
            'Invalid lock wait or retry interval',
        );
        $timeout = $seconds * 1000000000;
        $sleep = $sleepMilliseconds * 1000000;
        $started = \clock_gettime_ns(\CLOCK_MONOTONIC);
        while (true) {
            $acquired = await $this->acquire();
            if ($acquired) break;
            $elapsed = \clock_gettime_ns(\CLOCK_MONOTONIC) - $started;
            if ($sleep >= $timeout - $elapsed)
                throw new LockTimeoutException(
                    'Timed out waiting for the cache lock ['.$this->name.']',
                );
            await \HH\Asio\usleep($sleepMilliseconds * 1000);
        }
        try {
            return await $callback();
        } finally {
            await $this->release();
        }
    }

    public function betweenBlockedAttemptsSleepFor(int $milliseconds): this {
        $this->sleepMilliseconds = $milliseconds;
        return $this;
    }

    public function owner(): string {
        return $this->owner;
    }
    public async function ownsSql(\Hacklar\Executor $db): Awaitable<bool> {
        invariant(
            $this->db is \Illuminate\Database\Connection,
            'Expected a database-backed lock',
        );
        $query = \Hacklar\Sql::raw(
            'SELECT owner, expires FROM lara_locks WHERE id = ',
        )
            ->then(\Hacklar\Sql::value($this->id));
        if (
            $db is \Hacklar\Transaction &&
            $db->dialect() === \Hacklar\Dialect::MYSQL
        )
            $query = $query->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        return ($row['owner'] ?? null) === $this->owner &&
            \Hacklar\Value::integer($row['expires'] ?? 0) > \time();
    }

    public async function refresh(?int $seconds = null): Awaitable<bool> {
        $ttl = $seconds ?? $this->seconds;
        invariant($ttl > 0, 'Expected positive lock duration');
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $lua =
                "if redis.call('GET',KEYS[1])==ARGV[1] then return redis.call('EXPIRE',KEYS[1],ARGV[2]) else return 0 end";
            return await $db->command(
                vec['EVAL', $lua, '1', $this->id, $this->owner, (string)$ttl],
            ) ===
                1;
        }
        return await $db->transaction(
            async $tx ==> {
                if (!await $this->ownsSql($tx)) return false;
                await $tx->execute(
                    \Hacklar\Sql::raw('UPDATE lara_locks SET expires = ')
                        ->then(\Hacklar\Sql::value(\time() + $ttl))
                        ->then(\Hacklar\Sql::raw(' WHERE id = '))
                        ->then(\Hacklar\Sql::value($this->id))
                        ->then(\Hacklar\Sql::raw(' AND owner = '))
                        ->then(\Hacklar\Sql::value($this->owner)),
                );
                return true;
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }
    public async function release(): Awaitable<bool> {
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $script =
                "if redis.call('GET',KEYS[1]) == ARGV[1] then return redis.call('DEL',KEYS[1]) else return 0 end";
            return await $db->command(
                vec['EVAL', $script, '1', $this->id, $this->owner],
            ) ===
                1;
        }
        $result = await $db->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_locks WHERE id = ')
                ->then(\Hacklar\Sql::value($this->id))
                ->then(\Hacklar\Sql::raw(' AND owner = '))
                ->then(\Hacklar\Sql::value($this->owner)),
        );
        return $result['affected'] === 1;
    }

    // The owner token currently holding the lock, if it is held.
    public async function getCurrentOwner(): Awaitable<?string> {
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $owner = await $db->command(vec['GET', $this->id]);
            return $owner is string ? $owner : null;
        }
        $row = (
            await $db->execute(
                \Hacklar\Sql::raw('SELECT owner FROM lara_locks WHERE id = ')
                    ->then(\Hacklar\Sql::value($this->id))
                    ->then(\Hacklar\Sql::raw(' AND expires > '))
                    ->then(\Hacklar\Sql::value(\time())),
            )
        )['rows'][0] ??
            null;
        $owner = $row['owner'] ?? null;
        return $owner is string ? $owner : null;
    }

    public async function isLocked(): Awaitable<bool> {
        return (await $this->getCurrentOwner()) is nonnull;
    }

    public async function isOwnedBy(?string $owner): Awaitable<bool> {
        return (await $this->getCurrentOwner()) === $owner;
    }

    public function isOwnedByCurrentProcess(): Awaitable<bool> {
        return $this->isOwnedBy($this->owner);
    }

    // Releases the lock whoever holds it.
    public async function forceRelease(): Awaitable<void> {
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            await $db->command(vec['DEL', $this->id]);
            return;
        }
        await $db->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_locks WHERE id = ')
                ->then(\Hacklar\Sql::value($this->id)),
        );
    }
}
