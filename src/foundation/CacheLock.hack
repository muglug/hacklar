namespace Lara;

use namespace HH\Lib\SecureRandom;

case type LockBackend = Database | Redis;

final class CacheLock {
  private function __construct(
    private LockBackend $db,
    private string $id,
    private string $owner,
  ) {}

  public static async function acquire(
    LockBackend $db,
    string $key,
    int $ttl,
  ): Awaitable<?CacheLock> {
    invariant($ttl > 0, 'Expected positive lock duration');
    $id = \hash('sha256', $key) as string;
    $owner = SecureRandom\string(48, '0123456789abcdef');
    if ($db is Redis) {
      $id = $db->key('lock', $key);
      $reply =
        await $db->command(vec['SET', $id, $owner, 'NX', 'EX', (string)$ttl]);
      return $reply === 'OK' ? new CacheLock($db, $id, $owner) : null;
    }
    $acquired = await $db->transaction(
      async $tx ==> {
        await $tx->execute(
          Sql::raw('INSERT INTO lara_locks (id,expires) VALUES (')
            ->then(Sql::value($id))
            ->then(Sql::raw(',0)'))
            ->then(
              $tx->dialect() === Dialect::MYSQL
                ? Sql::raw(' ON DUPLICATE KEY UPDATE id=id')
                : Sql::raw(' ON CONFLICT(id) DO NOTHING'),
            ),
        );
        $now = \time();
        $claim = await $tx->execute(
          Sql::raw('UPDATE lara_locks SET owner = ')->then(Sql::value($owner))
            ->then(Sql::raw(', expires = '))
            ->then(Sql::value($now + $ttl))
            ->then(Sql::raw(' WHERE id = '))
            ->then(Sql::value($id))
            ->then(Sql::raw(' AND expires <= '))
            ->then(Sql::value($now)),
        );
        return $claim['affected'] === 1;
      },
      $db->dialect() === Dialect::SQLITE,
    );
    return $acquired ? new CacheLock($db, $id, $owner) : null;
  }

  public function owner(): string {
    return $this->owner;
  }
  public static function restore(
    LockBackend $db,
    string $key,
    string $owner,
  ): CacheLock {
    $id =
      $db is Redis ? $db->key('lock', $key) : \hash('sha256', $key) as string;
    return new CacheLock($db, $id, $owner);
  }

  public async function ownsSql(Executor $db): Awaitable<bool> {
    invariant($this->db is Database, 'Expected a database-backed lock');
    $query = Sql::raw('SELECT owner, expires FROM lara_locks WHERE id = ')
      ->then(Sql::value($this->id));
    if ($db is Transaction && $db->dialect() === Dialect::MYSQL)
      $query = $query->then(Sql::raw(' FOR UPDATE'));
    $row = (await $db->execute($query))['rows'][0] ?? null;
    return ($row['owner'] ?? null) === $this->owner &&
      Value::integer($row['expires'] ?? 0) > \time();
  }

  public async function refresh(int $ttl): Awaitable<bool> {
    invariant($ttl > 0, 'Expected positive lock duration');
    $db = $this->db;
    if ($db is Redis) {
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
          Sql::raw('UPDATE lara_locks SET expires = ')
            ->then(Sql::value(\time() + $ttl))
            ->then(Sql::raw(' WHERE id = '))
            ->then(Sql::value($this->id))
            ->then(Sql::raw(' AND owner = '))
            ->then(Sql::value($this->owner)),
        );
        return true;
      },
      $db->dialect() === Dialect::SQLITE,
    );
  }
  public async function release(): Awaitable<bool> {
    $db = $this->db;
    if ($db is Redis) {
      $script =
        "if redis.call('GET',KEYS[1]) == ARGV[1] then return redis.call('DEL',KEYS[1]) else return 0 end";
      return await $db->command(
        vec['EVAL', $script, '1', $this->id, $this->owner],
      ) ===
        1;
    }
    $result = await $db->execute(
      Sql::raw('DELETE FROM lara_locks WHERE id = ')
        ->then(Sql::value($this->id))
        ->then(Sql::raw(' AND owner = '))
        ->then(Sql::value($this->owner)),
    );
    return $result['affected'] === 1;
  }
}
