namespace Lara\Test;

use namespace HH\Lib\C;
use namespace Illuminate\{
  Cache,
  Container,
  Database,
  Events,
  Http,
  Routing,
  Validation,
};

final class ParityService {
  public function __construct(public string $value) {}
}

<<__EntryPoint>>
async function laravel_parity_tests(): Awaitable<void> {
  $container = new Container\Container();
  $container->singleton<ParityService>($_ ==> new ParityService('first'));
  invariant(
    $container->get<ParityService>()->value === 'first',
    'Resolve the original singleton',
  );
  $container->singleton<ParityService>($_ ==> new ParityService('second'));
  invariant(
    $container->get<ParityService>()->value === 'second',
    'Rebinding discards the old singleton',
  );

  $router = new Routing\Router();
  $router->get('/users/create', async $_ ==> new Http\Response(200, 'get'));
  $router->addRoute(
    \Lara\Method::POST,
    '/users/{id}',
    async $r ==> new Http\Response(201, $r->parameters['id'] ?? ''),
  );
  $response =
    await $router->dispatch(new Http\Request('POST', '/users/create'));
  invariant(
    $response->status === 201 && $response->body === 'create',
    'Route matching considers the requested method before returning 405',
  );
  $options =
    await $router->dispatch(new Http\Request('OPTIONS', '/users/create'));
  invariant(
    $options->status === 200 &&
      ($options->headers['Allow'] ?? '') === 'GET, HEAD, POST',
    'Automatic OPTIONS lists matching registered methods',
  );
  $ordered = new Routing\Router();
  $ordered->get('/users/{id}', async $_ ==> new Http\Response(200, 'first'));
  $ordered->get('/users/create', async $_ ==> new Http\Response(200, 'second'));
  invariant(
    (
      await $ordered->dispatch(new Http\Request('GET', '/users/create'))
    )->body ===
      'first',
    'Route registration order is preserved',
  );

  $get = new Http\Request(
    'GET',
    '/',
    '',
    dict[],
    dict[],
    dict['filter' => dict['name' => 'Ada']],
  );
  invariant(
    ($get->input()['filter'] ?? null) === dict['name' => 'Ada'],
    'Query arrays are available as input',
  );
  $json = new Http\Request(
    'POST',
    '/',
    '{"name":"Body"}',
    dict['content-type' => 'application/json'],
    dict[],
    dict['name' => 'Query', 'page' => '2'],
  );
  invariant(
    $json->input() === dict['name' => 'Body', 'page' => '2'],
    'Body values take precedence over query values',
  );
  invariant(
    (
      new Http\Request(
        'POST',
        '/',
        'invalid',
        dict['content-type' => 'application/json'],
      )
    )->json() ===
      dict[],
    'Malformed JSON decodes to an empty input bag',
  );
  $validation = new Validation\Validator(dict[
    'integer' => '12',
    'number' => '1.5',
    'text' => '你好',
    'date' => 'February 29, 2024',
  ]);
  $validation->field('optional', vec[Validation\Validator::email()]);
  $validation->field('integer', vec[Validation\Validator::positiveInteger()]);
  $validation->field('number', vec[Validation\Validator::number(1, 2)]);
  $validation->field('text', vec[Validation\Validator::text(2)]);
  $validation->field('date', vec[Validation\Validator::date()]);
  $validation->check();

  $events = new Events\Dispatcher<string>();
  $ordinary = new \HH\Lib\Ref(false);
  $events->onBroadcast(async ($_event, $_tx) ==> {
    throw new \RuntimeException('Broadcast failed');
  });
  $events->listen(async $_ ==> {
    $ordinary->value = true;
  });
  try {
    await $events->dispatch('event');
  } catch (\RuntimeException $_) {
  }
  invariant(!$ordinary->value, 'Broadcast failures stop listener dispatch');

  $db = await Database\Connectors\SQLiteConnector::connect(':memory:');
  try {
    await Database\Migrations\Migrator::run($db, \App\migrations());
    await \App\Models\Users::insert(
      $db,
      shape('id' => 1, 'name' => 'Original', 'email' => 'parity@example.org'),
    );
    await $db->transaction(async $_tx ==> {
      await \App\Models\Users::query($db)->where(#id, 1)
        ->update(shape('score' => 7));
      try {
        await \App\Models\Users::insert($db, shape(
          'id' => 1,
          'name' => 'Duplicate',
          'email' => 'duplicate@example.org',
        ));
      } catch (\Exception $_) {
      }
      await $db->transaction(async $_nested ==> {
        await \App\Models\Users::query($db)->where(#id, 1)
          ->update(shape('name' => 'Nested'));
      });
    });
    $user = await \App\Models\Users::find($db, 1);
    invariant(
      $user is nonnull &&
        $user->getAttribute(#score) === 7 &&
        $user->getAttribute(#name) === 'Nested',
      'Ambient queries, savepoints, and caught statement errors commit together',
    );
    $query = \App\Models\Users::query($db);
    $query->where(#id, 1);
    invariant(await $query->count() === 1, 'Where mutates the query builder');
    invariant(
      await \App\Models\Users::query($db)->update(shape('score' => 9)) === 1,
      'Unfiltered writes are allowed',
    );
    invariant(
      await \App\Models\Users::query($db)->delete() === 1,
      'Unfiltered deletes are allowed',
    );

    $cache = new Cache\Repository($db);
    invariant(
      await $cache->put('mixed', dict['enabled' => true, 'count' => 2]),
      'Cache writes return success',
    );
    invariant(
      (await $cache->get('mixed')) === dict['enabled' => true, 'count' => 2],
      'Cache values preserve their types',
    );
    await $cache->put('mixed', 'removed', 0);
    invariant(
      (await $cache->get('mixed', 'fallback')) === 'fallback',
      'A nonpositive TTL deletes the value',
    );
    await $cache->put('null', null, 60);
    invariant(
      !await $cache->add('null', 'replacement', 60),
      'Add does not replace a stored null',
    );
    invariant(
      (await $cache->increment('missing')) === false,
      'Database increments do not create missing keys',
    );

    $jobs = new \Lara\JobQueue($db);
    $job = new \Lara\TypedJob(
      'parity.missing',
      \App\Models\Users::jobModel()->required(),
    );
    $jobs->manageTyped($job, async ($_attempt, $_user) ==> {
      invariant_violation('Missing model reached its handler');
    });
    $attempt = await $jobs->attempt(
      $job->name,
      $job->input->encode(new \App\Models\Users($db, shape(
        'id' => 99,
        'name' => 'Gone',
        'email' => 'gone@example.org',
      ))),
    );
    invariant(
      $attempt['status'] === \Lara\JobAttemptStatus::FAILED,
      'Missing queued models fail by default',
    );

    $clock = new \Lara\Clock('UTC', 119);
    $limiter = new \Lara\RateLimiter($db, $clock);
    $first = await $limiter->hit('parity.window', 1, 60);
    $clock->advance(1);
    $second = await $limiter->hit('parity.window', 1, 60);
    invariant(
      $first->allowed() && !$second->allowed() && $second->retryAfter === 59,
      'Rate limits decay from the first hit rather than an epoch boundary',
    );
    $canonical = new Cache\RateLimiter(new Cache\Repository($db), $clock);
    invariant(
      await $canonical->hit('canonical') === 1,
      'Laravel hit returns the count',
    );
    $clock->advance(1);
    $hits = await $canonical->hit('canonical');
    $attempts = await $canonical->attempts('canonical');
    $available = await $canonical->availableIn('canonical');
    $limited = await $canonical->tooManyAttempts('canonical', 2);
    $remaining = await $canonical->remaining('canonical', 4);
    $retries = await $canonical->retriesLeft('canonical', 4);
    invariant(
      $hits === 2 &&
        $attempts === 2 &&
        $available === 59 &&
        $limited &&
        $remaining === 2 &&
        $retries === 2,
      'Canonical rate limits preserve the first-hit timer and expose attempts',
    );
    invariant(
      await $canonical->decrement('canonical', 60, 2) === 0,
      'Decrement returns the count',
    );
    invariant(
      await $canonical->resetAttempts('canonical'),
      'Reset returns cache deletion status',
    );
    invariant(
      await $canonical->availableIn('canonical') === 59,
      'Reset preserves the lockout timer',
    );
    await $canonical->clear('canonical');
    invariant(
      await $canonical->availableIn('canonical') === 0,
      'Clear removes the timer',
    );
    $executions = new \HH\Lib\Ref(0);
    $callback = async () ==> {
      $executions->value++;
      return null;
    };
    $accepted = await $canonical->attempt('callback', 1, $callback, 30);
    $rejected = await $canonical->attempt('callback', 1, $callback);
    invariant(
      $accepted === true && $rejected === false && $executions->value === 1,
      'Attempts preserve null success and skip callbacks after the limit',
    );
    await $canonical->increment('dates', new \DateInterval('PT60S'), 3);
    invariant(
      await $canonical->attempts('dates') === 3,
      'DateInterval decay accepts custom increments',
    );

    $count = new \HH\Lib\Ref(0);
    $schedule = new \Lara\SchedulePlan();
    $schedule->call('default', 60, async () ==> {
      $count->value++;
    });
    await $schedule->tick($db, $jobs, 120);
    await $schedule->tick($db, $jobs, 120);
    invariant(
      $count->value === 2,
      'Separate scheduler invocations run by default',
    );
    $single = new \Lara\SchedulePlan();
    $single->call(
      'single',
      60,
      async () ==> {
        $count->value++;
      },
      shape('on_one_server' => true),
    );
    await $single->tick($db, $jobs, 120);
    await $single->tick($db, $jobs, 120);
    invariant(
      $count->value === 3,
      'Single-server scheduling requires an explicit opt-in',
    );
  } finally {
    await $db->close();
  }
  echo "PHP Laravel parity regressions passed\n";
}
