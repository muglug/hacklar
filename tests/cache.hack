namespace Lara\Test;

use namespace Lara;

async function cache_contract(
  \Illuminate\Cache\Repository $cache,
): Awaitable<void> {
  concurrent {
    $first = await $cache->add('unique', '', 60);
    $second = await $cache->add('unique', '', 60);
  }
  $pulled = await $cache->pull('unique');
  invariant(
    $first !== $second && $pulled === '',
    'Only one caller added the value',
  );
  invariant((await $cache->pull('unique')) is null, 'Pull deletes');
  invariant(
    (await $cache->remember('miss', 30, async () ==> 'value')) === 'value',
    'Read through',
  );
  invariant(
    (await $cache->remember('miss', 30, async () ==> 'wrong')) === 'value',
    'Cache hit',
  );
  await $cache->add('counter', 0, 30);
  concurrent {
    $a = await $cache->increment('counter', 1, 30);
    $b = await $cache->increment('counter', 1, 30);
  }
  $decremented = await $cache->increment('counter', -1, 60);
  invariant($a is int && $b is int, 'Existing counters increment successfully');
  invariant($a + $b === 3 && $decremented === 1, 'Atomic signed counters');
}
<<__EntryPoint>>
async function cache_test(): Awaitable<void> {
  $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
  $open = $mysql
    ? \App\connect()
    : \Illuminate\Database\Connectors\SQLiteConnector::connect(':memory:');
  $db = await $open;
  try {
    await $db->execute(Lara\Sql::raw(
      'CREATE TEMPORARY TABLE lara_cache (id CHAR(64) PRIMARY KEY, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
    ));
    await $db->execute(Lara\Sql::raw(
      'CREATE TEMPORARY TABLE lara_locks (id CHAR(64) PRIMARY KEY, owner CHAR(48), expires BIGINT NOT NULL)',
    ));
    await cache_contract(new \Illuminate\Cache\Repository($db));
    $fallback = new \Illuminate\Cache\Repository(
      $db,
      'missing_cache_table',
      vec[new \Illuminate\Cache\Repository($db)],
    );
    $memo = $fallback->memo();
    invariant((await $memo->get('memo')) is null, 'Initial memo miss');
    await $fallback->put('memo', 'one', 60);
    invariant((await $memo->get('memo')) is null, 'Miss memoized');
    await $memo->put('memo', 'two', 60);
    invariant((await $memo->get('memo')) === 'two', 'Write invalidates memo');
    invariant(!(await $memo->add('memo', 'three', 60)), 'Add on existing memo');
    invariant((await $memo->pull('memo')) === 'two', 'Pull via fallback');
    invariant(
      (await $memo->increment('memo')) === false,
      'Missing database counters return false',
    );
    await $memo->add('memo', 0, 60);
    invariant((await $memo->increment('memo', 2)) === 2, 'Fallback counter');
    await $memo->forget('memo');
    invariant((await $memo->get('memo')) is null, 'Forgot memoized value');
    $flexible =
      new Lara\FlexibleCache(new \Illuminate\Cache\Repository($db), $db);
    $pending = new \Illuminate\Support\Defer\DeferredCallbackCollection();
    $loads = new \HH\Lib\Ref(0);
    $load = async () ==> {
      $loads->value++;
      return "test:\0".(string)$loads->value;
    };
    invariant(
      (await $flexible->remember('report', 0, 10, $pending, $load)) ===
        "test:\0001",
      'Cold read',
    );
    await $flexible->remember('report', 0, 10, $pending, $load);
    await $flexible->remember('report', 0, 10, $pending, $load);
    invariant($loads->value === 1, 'Stale read defers refresh');
    await $pending->run();
    invariant($loads->value === 2, 'Single refresh for duplicate reads');
    $lock = (await \Illuminate\Cache\Lock::acquire($db, 'held', 15)) as nonnull;
    $other = \Illuminate\Cache\Lock::restore($db, 'held', 'different');
    invariant(!(await $other->refresh(90)), 'Foreign owner cannot renew');
    $restored = \Illuminate\Cache\Lock::restore($db, 'held', $lock->owner());
    invariant(await $restored->refresh(30), 'Owning worker renews');
    invariant(await $restored->release(), 'Owning worker releases');
  } finally {
    await $db->close();
  }
}
