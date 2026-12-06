namespace Lara\Test;

use namespace Lara;
use type Illuminate\Cache\RateLimiter;
use type Illuminate\Cache\RateLimiting\{GlobalLimit, Limit, Unlimited};
use type Illuminate\Http\{Request, Response};

enum NamedCacheLimiter: string {
  BY_USER = 'by-user';
}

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
async function named_rate_limiter_contract(
  \Illuminate\Cache\Repository $cache,
): Awaitable<void> {
  $rate = new RateLimiter($cache);
  invariant($rate->limiter('missing') is null, 'Missing limiter is absent');
  $rate->for(NamedCacheLimiter::BY_USER, (mixed ...$args) ==> {
    $key = ($args[0] as string).':'.($args[1] as string);
    return vec[
      Limit::perSecond(1, 30)->by($key),
      Limit::perMinute(5, 2)->by($key),
      Limit::perHour(10)->by('other'),
    ];
  })
    ->for(7, (mixed ...$_args) ==> Limit::none());

  $byUser = $rate->limiter('by-user') as nonnull;
  $alice = $byUser('tenant', 'alice');
  $bob = $byUser('tenant', 'bob');
  invariant($alice is vec<_> && $bob is vec<_>, 'Expected stacked limits');
  invariant(
    $alice[0]->key === 'tenant:alice:attempts:1:decay:30' &&
      $alice[1]->key === 'tenant:alice:attempts:5:decay:120' &&
      $alice[2]->key === 'other' &&
      $bob[0]->key === 'tenant:bob:attempts:1:decay:30',
    'Duplicate keys preserve their prefix and separate the configured windows',
  );
  await $rate->hit((string)$alice[0]->key, $alice[0]->decaySeconds);
  $fastLimited = await $rate->tooManyAttempts((string)$alice[0]->key, 1);
  $slowLimited = await $rate->tooManyAttempts((string)$alice[1]->key, 5);
  $otherLimited = await $rate->tooManyAttempts((string)$bob[0]->key, 1);
  invariant(
    $fastLimited && !$slowLimited && !$otherLimited,
    'The resolved keys isolate cache counters by window and user',
  );

  $unlimited = $rate->limiter('7') as nonnull;
  $none = $unlimited();
  invariant(
    $none is Unlimited &&
      $none->key === '' &&
      $none->maxAttempts === \PHP_INT_MAX &&
      $none->decaySeconds === 60,
    'Integer names normalize and none returns an unlimited global limit',
  );

  $rate->for('by-user', (mixed ...$_args) ==> new Response(409, 'override'));
  $replacement = $rate->limiter(NamedCacheLimiter::BY_USER) as nonnull;
  $override = $replacement();
  invariant(
    $override is Response &&
      $override->status === 409 &&
      $byUser('tenant', 'alice') is vec<_>,
    'Re-registration updates later lookups and preserves a resolved callback',
  );

  $rate->for(
    'global',
    (mixed ...$_args) ==> dict[
      'one' => new GlobalLimit(4, 5),
      'two' => Limit::perMinutes(2, 8),
      'three' => Limit::perDay(11, 2)->by('separate'),
    ],
  );
  $global = ($rate->limiter('global') as nonnull)();
  invariant($global is dict<_, _>, 'Expected the original dictionary');
  $other = $global['three'] ?? null;
  invariant(
    ($global['one'] ?? null)?->key === 'attempts:4:decay:5' &&
      ($global['two'] ?? null)?->key === 'attempts:8:decay:120' &&
      $other?->key === 'separate' &&
      $other?->decaySeconds === 172800,
    'Global duplicates receive unprefixed keys and preserve named entries',
  );

  $keyed = Limit::perSecond(2)->by('0')
    ->after($response ==> $response->status === 500)
    ->response(
      ($_request, $headers) ==>
        new Response(429, (string)($headers['Retry-After'] ?? 0)),
    );
  $rate->for('one', (mixed ...$_args) ==> $keyed);
  $single = ($rate->limiter('one') as nonnull)();
  invariant($single is Limit, 'Single limits pass through');
  $after = $single->afterCallback as nonnull;
  $response = $single->responseCallback as nonnull;
  invariant(
    $single->key === '0' &&
      $single->fallbackKey() === 'attempts:2:decay:1' &&
      $after(new Response(500, '')) &&
      $response(new Request('GET', '/'), dict['Retry-After' => 2])->body ===
        '2',
    'Single limits retain their key and both configured callbacks',
  );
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
    $cache = new \Illuminate\Cache\Repository($db);
    await cache_contract($cache);
    await named_rate_limiter_contract($cache);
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
