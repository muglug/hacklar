namespace Illuminate\Cache;

use namespace HH\Lib\SecureRandom;
final class Lock {
    private function __construct(
        private \Lara\LockBackend $db,
        private string $id,
        private string $owner,
    ) {}

    public static async function acquire(
        \Lara\LockBackend $db,
        string $key,
        int $ttl,
    ): Awaitable<?\Illuminate\Cache\Lock> {
        invariant($ttl > 0, 'Expected positive lock duration');
        $id = \hash('sha256', $key) as string;
        $owner = SecureRandom\string(48, '0123456789abcdef');
        if ($db is \Lara\Redis) {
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
                    \Lara\Sql::raw(
                        'INSERT INTO lara_locks (id,expires) VALUES (',
                    )
                        ->then(\Lara\Sql::value($id))
                        ->then(\Lara\Sql::raw(',0)'))
                        ->then(
                            $tx->dialect() === \Lara\Dialect::MYSQL
                                ? \Lara\Sql::raw(
                                    ' ON DUPLICATE KEY UPDATE id=id',
                                )
                                : \Lara\Sql::raw(' ON CONFLICT(id) DO NOTHING'),
                        ),
                );
                $now = \time();
                $claim = await $tx->execute(
                    \Lara\Sql::raw('UPDATE lara_locks SET owner = ')
                        ->then(\Lara\Sql::value($owner))
                        ->then(\Lara\Sql::raw(', expires = '))
                        ->then(\Lara\Sql::value($now + $ttl))
                        ->then(\Lara\Sql::raw(' WHERE id = '))
                        ->then(\Lara\Sql::value($id))
                        ->then(\Lara\Sql::raw(' AND expires <= '))
                        ->then(\Lara\Sql::value($now)),
                );
                return $claim['affected'] === 1;
            },
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
        return $acquired ? new \Illuminate\Cache\Lock($db, $id, $owner) : null;
    }

    public function owner(): string {
        return $this->owner;
    }
    public static function restore(
        \Lara\LockBackend $db,
        string $key,
        string $owner,
    ): \Illuminate\Cache\Lock {
        $id = $db is \Lara\Redis
            ? $db->key('lock', $key)
            : \hash('sha256', $key) as string;
        return new \Illuminate\Cache\Lock($db, $id, $owner);
    }

    public async function ownsSql(\Lara\Executor $db): Awaitable<bool> {
        invariant(
            $this->db is \Illuminate\Database\Connection,
            'Expected a database-backed lock',
        );
        $query =
            \Lara\Sql::raw('SELECT owner, expires FROM lara_locks WHERE id = ')
                ->then(\Lara\Sql::value($this->id));
        if ($db is \Lara\Transaction && $db->dialect() === \Lara\Dialect::MYSQL)
            $query = $query->then(\Lara\Sql::raw(' FOR UPDATE'));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        return ($row['owner'] ?? null) === $this->owner &&
            \Lara\Value::integer($row['expires'] ?? 0) > \time();
    }

    public async function refresh(int $ttl): Awaitable<bool> {
        invariant($ttl > 0, 'Expected positive lock duration');
        $db = $this->db;
        if ($db is \Lara\Redis) {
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
                    \Lara\Sql::raw('UPDATE lara_locks SET expires = ')
                        ->then(\Lara\Sql::value(\time() + $ttl))
                        ->then(\Lara\Sql::raw(' WHERE id = '))
                        ->then(\Lara\Sql::value($this->id))
                        ->then(\Lara\Sql::raw(' AND owner = '))
                        ->then(\Lara\Sql::value($this->owner)),
                );
                return true;
            },
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
    }
    public async function release(): Awaitable<bool> {
        $db = $this->db;
        if ($db is \Lara\Redis) {
            $script =
                "if redis.call('GET',KEYS[1]) == ARGV[1] then return redis.call('DEL',KEYS[1]) else return 0 end";
            return await $db->command(
                vec['EVAL', $script, '1', $this->id, $this->owner],
            ) ===
                1;
        }
        $result = await $db->execute(
            \Lara\Sql::raw('DELETE FROM lara_locks WHERE id = ')
                ->then(\Lara\Sql::value($this->id))
                ->then(\Lara\Sql::raw(' AND owner = '))
                ->then(\Lara\Sql::value($this->owner)),
        );
        return $result['affected'] === 1;
    }
}
