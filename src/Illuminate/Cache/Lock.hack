namespace Illuminate\Cache;

use namespace HH\Lib\{Math, SecureRandom};
use type Illuminate\Contracts\Cache\LockTimeoutException;

final class Lock {
    use \Illuminate\Support\InteractsWithTime;
    private function __construct(
        private \Hacklar\LockBackend $db,
        private string $id,
        private string $owner,
    ) {}

    public static async function acquire(
        \Hacklar\LockBackend $db,
        string $key,
        int $ttl,
    ): Awaitable<?\Illuminate\Cache\Lock> {
        invariant($ttl > 0, 'Expected positive lock duration');
        $id = \hash('sha256', $key) as string;
        $owner = SecureRandom\string(48, '0123456789abcdef');
        if ($db is \Hacklar\Redis) {
            $id = $db->key('lock', $key);
            $reply = await $db->command(
                vec['SET', $id, $owner, 'NX', 'EX', (string)$ttl],
            );
            return $reply === 'OK'
                ? new \Illuminate\Cache\Lock($db, $id, $owner)
                : null;
        }
        $acquired = await $db->transaction(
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
        return $acquired ? new \Illuminate\Cache\Lock($db, $id, $owner) : null;
    }

    public static async function block(
        \Hacklar\LockBackend $db,
        string $key,
        int $ttl,
        int $seconds,
        int $sleepMilliseconds = 250,
    ): Awaitable<Lock> {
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
        do {
            $lock = await self::acquire($db, $key, $ttl);
            if ($lock is nonnull) return $lock;
            $elapsed = \clock_gettime_ns(\CLOCK_MONOTONIC) - $started;
            if ($sleep >= $timeout - $elapsed) break;
            await \HH\Asio\usleep($sleepMilliseconds * 1000);
        } while (\clock_gettime_ns(\CLOCK_MONOTONIC) - $started < $timeout);

        throw new LockTimeoutException('Timed out waiting for a cache lock');
    }

    public function owner(): string {
        return $this->owner;
    }
    public static function restore(
        \Hacklar\LockBackend $db,
        string $key,
        string $owner,
    ): \Illuminate\Cache\Lock {
        $id = $db is \Hacklar\Redis
            ? $db->key('lock', $key)
            : \hash('sha256', $key) as string;
        return new \Illuminate\Cache\Lock($db, $id, $owner);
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

    public async function refresh(int $ttl): Awaitable<bool> {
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
