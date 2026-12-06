namespace Lara;

case type CacheBackend = Executor | Redis;

interface CacheStore {
  public function get(string $key): Awaitable<?string>;
  public function put(string $key, string $value, int $ttl): Awaitable<void>;
  public function add(string $key, string $value, int $ttl): Awaitable<bool>;
  public function pull(string $key): Awaitable<?string>;
  public function increment(string $key, int $delta, int $ttl): Awaitable<int>;
  public function forget(string $key): Awaitable<void>;
}

final class Cache implements CacheStore {
  private vec<CacheStore> $stores;
  public function __construct(
    CacheBackend $db,
    string $table = 'lara_cache',
    vec<CacheStore> $fallback = vec[],
  ) {
    $first = new DriverCache($db, $table);
    $this->stores = \HH\Lib\Vec\concat(vec[$first], $fallback);
  }
  private async function through<T>(
    (function(CacheStore): Awaitable<T>) $action,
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
  public function get(string $key): Awaitable<?string> {
    return $this->through($s ==> $s->get($key));
  }
  public async function put(
    string $key,
    string $value,
    int $ttl,
  ): Awaitable<void> {
    await $this->through($s ==> $s->put($key, $value, $ttl));
  }
  public function add(string $key, string $value, int $ttl): Awaitable<bool> {
    return $this->through($s ==> $s->add($key, $value, $ttl));
  }
  public function pull(string $key): Awaitable<?string> {
    return $this->through($s ==> $s->pull($key));
  }
  public function increment(string $key, int $delta, int $ttl): Awaitable<int> {
    return $this->through($s ==> $s->increment($key, $delta, $ttl));
  }
  public async function forget(string $key): Awaitable<void> {
    await $this->through($s ==> $s->forget($key));
  }

  public async function remember(
    string $key,
    int $ttl,
    (function(): Awaitable<string>) $load,
  ): Awaitable<string> {
    $value = await $this->get($key);
    if ($value is nonnull) return $value;
    $value = await $load();
    await $this->put($key, $value, $ttl);
    return $value;
  }
  public function memo(): MemoCache {
    return new MemoCache($this);
  }
}

final class MemoCache implements CacheStore {
  private int $generation = 0;
  private dict<string, shape('id' => int, 'pending' => Awaitable<?string>)>
    $reads = dict[];
  public function __construct(private CacheStore $store) {}
  public async function get(string $key): Awaitable<?string> {
    $read = $this->reads[$key] ?? null;
    if ($read is null) {
      $this->generation++;
      $read =
        shape('id' => $this->generation, 'pending' => $this->store->get($key));
      $this->reads[$key] = $read;
    }
    try {
      return await $read['pending'];
    } catch (\Throwable $error) {
      $current = $this->reads[$key] ?? null;
      if (($current['id'] ?? null) === $read['id']) unset($this->reads[$key]);
      throw $error;
    }
  }
  public async function put(
    string $key,
    string $value,
    int $ttl,
  ): Awaitable<void> {
    try {
      await $this->store->put($key, $value, $ttl);
    } finally {
      unset($this->reads[$key]);
    }
  }
  public async function add(
    string $key,
    string $value,
    int $ttl,
  ): Awaitable<bool> {
    try {
      return await $this->store->add($key, $value, $ttl);
    } finally {
      unset($this->reads[$key]);
    }
  }
  public async function pull(string $key): Awaitable<?string> {
    try {
      return await $this->store->pull($key);
    } finally {
      unset($this->reads[$key]);
    }
  }
  public async function increment(
    string $key,
    int $delta,
    int $ttl,
  ): Awaitable<int> {
    try {
      return await $this->store->increment($key, $delta, $ttl);
    } finally {
      unset($this->reads[$key]);
    }
  }
  public async function forget(string $key): Awaitable<void> {
    try {
      await $this->store->forget($key);
    } finally {
      unset($this->reads[$key]);
    }
  }
}

final class DriverCache implements CacheStore {
  public function __construct(
    private CacheBackend $db,
    private string $table = 'lara_cache',
  ) {}

  public async function put(
    string $key,
    string $value,
    int $ttl,
  ): Awaitable<void> {
    invariant($ttl > 0, 'Expected a positive TTL');
    $db = $this->db;
    if ($db is Redis) {
      invariant(
        await $db->command(
          vec['SET', $db->key('cache', $key), $value, 'EX', (string)$ttl],
        ) ===
          'OK',
        'Redis cache write failed',
      );
      return;
    }
    $fields = dict['contents' => $value, 'expires' => \time() + $ttl];
    $row = $fields;
    $row['id'] = (\hash('sha256', $key) as string);
    await Writes::insert($db, $this->table, vec[$row], $fields);
  }

  public async function get(string $key): Awaitable<?string> {
    $db = $this->db;
    if ($db is Redis)
      return (await $db->command(vec['GET', $db->key('cache', $key)]))
        as ?string;
    $result = await $db->execute(
      Sql::raw('SELECT contents FROM ')->then(Sql::identifier($this->table))
        ->then(Sql::raw(' WHERE id = '))
        ->then(Sql::value((\hash('sha256', $key) as string)))
        ->then(Sql::raw(' AND expires > '))
        ->then(Sql::value(\time())),
    );
    return ($result['rows'][0]['contents'] ?? null) as ?string;
  }

  private async function locked<T>(
    string $key,
    (function(DriverCache, ?string): Awaitable<T>) $action,
  ): Awaitable<T> {
    $db = $this->db;
    invariant(
      $db is Database || $db is Transaction || $db is ReadWriteConnection,
      'Atomic SQL cache operation requires a transaction-capable connection',
    );
    $id = \hash('sha256', $key) as string;
    $work = async (Transaction $tx) ==> {
      // Inserting an expired placeholder locks both missing and existing keys
      // without two clients racing to insert after a concurrent first read.
      await Writes::insert(
        $tx,
        $this->table,
        vec[dict['id' => $id, 'contents' => '', 'expires' => 0]],
        dict['id' => $id],
      );
      $cache = new DriverCache($tx, $this->table);
      return await $action($cache, await $cache->get($key));
    };
    if ($db is Transaction) return await $db->guard($work);
    return await $db->transaction($work, $db->dialect() === Dialect::SQLITE);
  }
  public async function add(
    string $key,
    string $value,
    int $ttl,
  ): Awaitable<bool> {
    invariant($ttl > 0, 'Expected a positive TTL');
    $db = $this->db;
    if ($db is Redis)
      return await $db->command(
        vec['SET', $db->key('cache', $key), $value, 'EX', (string)$ttl, 'NX'],
      ) ===
        'OK';
    return await $this->locked($key, async ($cache, $old) ==> {
      if ($old is nonnull) return false;
      await $cache->put($key, $value, $ttl);
      return true;
    });
  }
  public async function pull(string $key): Awaitable<?string> {
    $db = $this->db;
    if ($db is Redis)
      return (await $db->command(vec['GETDEL', $db->key('cache', $key)]))
        as ?string;
    return await $this->locked($key, async ($cache, $old) ==> {
      await $cache->forget($key);
      return $old;
    });
  }
  // The supplied TTL applies when creating a counter. Incrementing a live
  // counter preserves its original expiry.
  public async function increment(
    string $key,
    int $delta,
    int $ttl,
  ): Awaitable<int> {
    invariant($ttl > 0, 'Expected a positive TTL');
    $db = $this->db;
    if ($db is Redis) {
      $lua =
        "local exists=redis.call('EXISTS',KEYS[1]); redis.call('INCRBY',KEYS[1],ARGV[1]); if exists==0 then redis.call('EXPIRE',KEYS[1],ARGV[2]) end; return redis.call('GET',KEYS[1])";
      return Value::integer(await $db->command(vec[
        'EVAL',
        $lua,
        '1',
        $db->key('cache', $key),
        (string)$delta,
        (string)$ttl,
      ]));
    }
    return await $this->locked($key, async ($cache, $old) ==> {
      if ($old is null) {
        await $cache->put($key, (string)$delta, $ttl);
        return $delta;
      }
      $previous = Value::integer($old);
      invariant(
        !($delta > 0 && $previous > \PHP_INT_MAX - $delta) &&
          !($delta < 0 && $previous < \PHP_INT_MIN - $delta),
        'Cache counter overflow',
      );
      $next = $previous + $delta;
      $tx = $cache->db as Transaction;
      await $tx->execute(
        Sql::raw('UPDATE ')->then(Sql::identifier($this->table))
          ->then(Sql::raw(' SET contents = '))
          ->then(Sql::value((string)$next))
          ->then(Sql::raw(' WHERE id = '))
          ->then(Sql::value(\hash('sha256', $key) as string)),
      );
      return $next;
    });
  }

  public async function forget(string $key): Awaitable<void> {
    $db = $this->db;
    if ($db is Redis) {
      await $db->command(vec['DEL', $db->key('cache', $key)]);
      return;
    }
    await $db->execute(
      Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table))
        ->then(Sql::raw(' WHERE id = '))
        ->then(Sql::value((\hash('sha256', $key) as string))),
    );
  }
}
