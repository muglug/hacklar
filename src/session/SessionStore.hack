namespace Lara;

use namespace HH\Lib\Str;

// Replacing an existing entry must compare its revision, check expiry and
// invalidate its old ID atomically when rotating. IDs supplied here are hashes.
type SessionEntry = shape('revision' => string, 'contents' => string);
interface SessionStore {
  public function read(string $id): Awaitable<?SessionEntry>;
  public function replace(
    string $id,
    ?string $expected,
    string $nextId,
    SessionEntry $entry,
    int $ttl,
  ): Awaitable<bool>;
}

final class SqlSessionStore implements SessionStore {
  public function __construct(private Database $db) {}
  public async function read(string $id): Awaitable<?SessionEntry> {
    $result = await $this->db->execute(
      Sql::raw('SELECT revision, contents FROM lara_session_data WHERE id = ')
        ->then(Sql::value($id))
        ->then(Sql::raw(' AND expires > '))
        ->then(Sql::value(\time())),
    );
    $row = $result['rows'][0] ?? null;
    return $row is null
      ? null
      : shape(
          'revision' => ($row['revision'] ?? null) as string,
          'contents' => ($row['contents'] ?? null) as string,
        );
  }
  public async function replace(
    string $id,
    ?string $expected,
    string $nextId,
    SessionEntry $entry,
    int $ttl,
  ): Awaitable<bool> {
    $fields = dict[
      'id' => $nextId,
      'revision' => $entry['revision'],
      'contents' => $entry['contents'],
      'expires' => \time() + $ttl,
    ];
    if ($expected is null) {
      await Writes::insert($this->db, 'lara_session_data', vec[$fields]);
      return true;
    }
    $result = await $this->db->execute(
      Sql::raw('UPDATE lara_session_data SET ')
        ->then(Writes::assignments($fields))
        ->then(Sql::raw(' WHERE id = '))
        ->then(Sql::value($id))
        ->then(Sql::raw(' AND revision = '))
        ->then(Sql::value($expected))
        ->then(Sql::raw(' AND expires > '))
        ->then(Sql::value(\time())),
    );
    return $result['affected'] === 1;
  }
}

final class RedisSessionStore implements SessionStore {
  public function __construct(private Redis $redis) {}
  private function key(string $id): string {
    return $this->redis->key('{sessions}', $id);
  }
  public async function read(string $id): Awaitable<?SessionEntry> {
    $value = await $this->redis->command(vec['GET', $this->key($id)]);
    if ($value is null) return null;
    $bytes = $value as string;
    return shape(
      'revision' => Str\slice($bytes, 0, 32),
      'contents' => Str\slice($bytes, 32),
    );
  }
  public async function replace(
    string $id,
    ?string $expected,
    string $nextId,
    SessionEntry $entry,
    int $ttl,
  ): Awaitable<bool> {
    $value = $entry['revision'].$entry['contents'];
    if ($expected is null)
      return await $this->redis->command(
        vec['SET', $this->key($nextId), $value, 'EX', (string)$ttl, 'NX'],
      ) ===
        'OK';
    return await $this->redis->command(vec[
      'EVAL',
      "local old=redis.call('GET',KEYS[1])
       if not old or string.sub(old,1,32)~=ARGV[1] then return 0 end
       if KEYS[1]~=KEYS[2] then
         if redis.call('EXISTS',KEYS[2])==1 then return 0 end
         redis.call('DEL',KEYS[1])
       end
       redis.call('SET',KEYS[2],ARGV[2],'EX',ARGV[3])
       return 1",
      '2',
      $this->key($id),
      $this->key($nextId),
      $expected,
      $value,
      (string)$ttl,
    ]) ===
      1;
  }
}
