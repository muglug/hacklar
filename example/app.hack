namespace App;

use namespace Lara;
use namespace App\Models;

type WorkflowStoreSelection = shape(
  'name' => string,
  ?'database' => Lara\Database,
  ?'driver' => Lara\WorkflowDriver,
  ?'connections' => Lara\QueueConnections,
);

function cacheTable(): Lara\Sql {
  return Lara\Sql::raw(
    'CREATE TABLE IF NOT EXISTS lara_cache (id CHAR(64) PRIMARY KEY, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
  );
}

function checkpointTable(): Lara\Sql {
  return Lara\Sql::raw(
    'CREATE TABLE IF NOT EXISTS lara_checkpoints (id CHAR(64) PRIMARY KEY, result TEXT)',
  );
}

function lockTable(): Lara\Sql {
  return Lara\Sql::raw(
    'CREATE TABLE IF NOT EXISTS lara_locks (id CHAR(64) PRIMARY KEY, owner CHAR(48), expires BIGINT NOT NULL)',
  );
}

function migrations(
  Lara\Dialect $dialect = Lara\Dialect::SQLITE,
): vec<Lara\Migration> {
  return \HH\Lib\Vec\concat(
    vec[
      shape(
        'id' => '001_create_users',
        'statements' => vec[Lara\Sql::raw(
          'CREATE TABLE IF NOT EXISTS users (
      id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL,
      email VARCHAR(255) NOT NULL UNIQUE, bio TEXT, score INTEGER NOT NULL DEFAULT 0
    )',
        )],
      ),
      shape(
        'id' => '002_create_posts',
        'statements' => vec[Lara\Sql::raw(
          'CREATE TABLE IF NOT EXISTS posts (
      id BIGINT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL,
      rating DOUBLE, FOREIGN KEY (user_id) REFERENCES users(id)
    )',
        )],
      ),
      shape(
        'id' => '003_runtime',
        'statements' => vec[
          cacheTable(),
          Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_jobs (id CHAR(48) PRIMARY KEY, name VARCHAR(160) NOT NULL, payload TEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL)',
          ),
        ],
      ),
      shape(
        'id' => '004_broadcasts',
        'statements' => vec[
          $dialect === Lara\Dialect::MYSQL
            ? Lara\Sql::raw(
                'CREATE TABLE IF NOT EXISTS lara_broadcasts (id BIGINT PRIMARY KEY AUTO_INCREMENT, channel VARCHAR(190) NOT NULL, message TEXT NOT NULL, INDEX(channel,id))',
              )
            : Lara\Sql::raw(
                'CREATE TABLE IF NOT EXISTS lara_broadcasts (id INTEGER PRIMARY KEY, channel VARCHAR(190) NOT NULL, message TEXT NOT NULL)',
              ),
        ],
      ),
      shape(
        'id' => '005_limits',
        'statements' => vec[Lara\Sql::raw(
          'CREATE TABLE IF NOT EXISTS lara_limits (id CHAR(64) PRIMARY KEY, window_start BIGINT NOT NULL, hits BIGINT NOT NULL)',
        )],
      ),
      shape(
        'id' => '006_work',
        'statements' => vec[
          checkpointTable(),
          Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_schedule (id CHAR(64) PRIMARY KEY, last_slot BIGINT NOT NULL)',
          ),
        ],
      ),
      shape(
        'id' => '007_follows',
        'statements' => vec[Lara\Sql::raw(
          'CREATE TABLE IF NOT EXISTS follows (follower_id BIGINT NOT NULL, followed_id BIGINT NOT NULL, PRIMARY KEY (follower_id, followed_id), FOREIGN KEY (follower_id) REFERENCES users(id), FOREIGN KEY (followed_id) REFERENCES users(id))',
        )],
      ),
      shape(
        'id' => '008_accounts',
        'statements' => vec[
          Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_accounts (id CHAR(64) PRIMARY KEY, password_hash VARCHAR(255), token_hash CHAR(64), expires BIGINT)',
          ),
          Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
          ),
        ],
      ),
      shape(
        'id' => '009_features_locks',
        'statements' => vec[
          Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_features (id CHAR(64) PRIMARY KEY, enabled INTEGER NOT NULL)',
          ),
          lockTable(),
        ],
      ),
      shape(
        'id' => '010_oauth',
        'statements' => vec[Lara\Sql::raw(
          'CREATE TABLE IF NOT EXISTS lara_oauth_states (id CHAR(64) PRIMARY KEY, verifier CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
        )],
      ),
    ],
    Migrations\registered($dialect),
    packages()->migrations($dialect),
  );
}

function workflowMigrations(Lara\Dialect $dialect): vec<Lara\Migration> {
  $migrations = vec[shape(
    'id' => 'workflow_runtime',
    'statements' => vec[cacheTable(), checkpointTable(), lockTable()],
  )];
  $included = keyset[
    '019_workflow_runs',
    '022_workflow_messages',
    '024_workflow_attributes',
    '026_workflow_retention',
    '027_workflow_inputs',
    '033_workflow_steps',
    '035_workflow_deliveries',
    '037_workflow_waits',
    '040_workflow_context',
    '047_workflow_tokens',
    '048_workflow_starts',
    '049_workflow_dispatches',
  ];
  foreach (Migrations\registered($dialect) as $migration) {
    $id = $migration['id'];
    if (\HH\Lib\C\contains($included, $id)) {
      $migrations[] = $migration;
    } else if ($id === '030_queue_names') {
      $migrations[] = shape(
        'id' => '030_workflow_queue_route',
        'statements' => vec[Migrations\workflow_queue_route_sql()],
      );
    }
  }
  return $migrations;
}

function setting(string $name, string $fallback): string {
  return Lara\Environment::get($name, $fallback);
}

function redis(?string $prefix = null, string $name = 'default'): Lara\Redis {
  invariant(
    $name === 'default' || $name === 'cache',
    'Unknown example Redis connection',
  );
  $database = Lara\Environment::integer('REDIS_DB', 0);
  $url = setting('REDIS_URL', '');
  $cluster = setting('REDIS_CLUSTER', '');
  if ($name === 'cache') {
    $database = Lara\Environment::integer('REDIS_CACHE_DB', $database);
    $url = setting('REDIS_CACHE_URL', $url);
    $cluster = setting(
      'REDIS_CACHE_CLUSTER',
      setting('REDIS_CACHE_URL', '') === '' ? $cluster : '',
    );
  }
  $prefix ??= setting('REDIS_PREFIX', 'larahack:');
  if ($cluster !== '') {
    invariant($database === 0, 'Redis Cluster supports only database 0');
    $seeds = \HH\Lib\Vec\map(
      \HH\Lib\Str\split($cluster, ','),
      $seed ==> \HH\Lib\Str\trim($seed),
    );
    return Lara\Redis::cluster($seeds, $prefix);
  }
  if ($url !== '') return Lara\Redis::fromUrl($url, $database, $prefix);
  return new Lara\Redis(
    setting('REDIS_HOST', '127.0.0.1'),
    Lara\Environment::integer('REDIS_PORT', 6379),
    setting('REDIS_PASSWORD', ''),
    setting('REDIS_USERNAME', ''),
    $database,
    $prefix,
  );
}

function redisConnections(): Lara\RedisConnections {
  $connections = new Lara\RedisConnections(redis());
  $connections->add('cache', redis(null, 'cache'));
  return $connections;
}

function cache(
  Lara\Database $db,
  ?Lara\RedisConnections $redis = null,
): Lara\Cache {
  $store = setting('CACHE_STORE', 'database');
  invariant(
    \HH\Lib\C\contains(keyset['database', 'redis', 'failover'], $store),
    'Unknown CACHE_STORE',
  );
  if ($store === 'database') return new Lara\Cache($db);
  $connection = $redis is null ? redis(null, 'cache') : $redis->get('cache');
  return $store === 'failover'
    ? new Lara\Cache($connection, 'lara_cache', vec[new Lara\Cache($db)])
    : new Lara\Cache($connection);
}

async function connect(
  ?string $host = null,
  ?string $file = null,
): Awaitable<Lara\Database> {
  $driver = setting('DB_CONNECTION', 'sqlite');
  if ($driver === 'mysql') {
    return await Lara\MysqlDriver::connect(
      $host ?? setting('DB_HOST', '127.0.0.1'),
      Lara\Environment::integer('DB_PORT', 3306),
      setting('DB_DATABASE', 'larahack'),
      setting('DB_USERNAME', ''),
      setting('DB_PASSWORD', ''),
    );
  }
  invariant($driver === 'sqlite', 'Unknown DB_CONNECTION %s', $driver);
  return await Lara\SqliteDriver::connect(
    $file ?? setting('DB_DATABASE', __DIR__.'/app.sqlite'),
  );
}

async function workflowStoreIdentity(Lara\Database $db): Awaitable<string> {
  if ($db->dialect() === Lara\Dialect::MYSQL) {
    $rows = (
      await $db->execute(Lara\Sql::raw(
        'SELECT @@server_uuid AS server_id, DATABASE() AS db_name',
      ))
    )['rows'];
    return 'mysql:'.
      (($rows[0]['server_id'] ?? null) as string).
      ':'.
      (($rows[0]['db_name'] ?? null) as string);
  }
  $rows = (await $db->execute(Lara\Sql::raw('PRAGMA database_list')))['rows'];
  foreach ($rows as $row) {
    if (($row['name'] ?? null) !== 'main') continue;
    $file = ($row['file'] ?? null) as string;
    if ($file === '') return 'sqlite:';
    $resolved = \realpath($file);
    return 'sqlite:'.($resolved is string ? $resolved : $file);
  }
  throw new \RuntimeException('SQLite did not identify its primary database');
}

async function openWorkflowStore(
  Lara\Database $primary,
): Awaitable<?WorkflowStoreSelection> {
  $store = setting('WORKFLOW_STORE', 'database');
  if ($store === 'database') return null;
  if ($store !== 'sql') {
    $registry = queueConnections();
    return shape(
      'name' => $store,
      'driver' => $registry->workflowDriver($store),
      'connections' => $registry,
    );
  }
  $name = setting('WORKFLOW_STORE_NAME', 'sql');
  Lara\QueueConnections::validateName($name);
  invariant(
    $name !== 'database',
    'The workflow store name database is reserved',
  );
  $driver =
    setting('DB_WORKFLOW_CONNECTION', setting('DB_CONNECTION', 'sqlite'));
  $database = setting('DB_WORKFLOW_DATABASE', '');
  invariant(
    $database !== '',
    'Set DB_WORKFLOW_DATABASE for the SQL workflow store',
  );
  if ($driver === 'mysql') {
    $db = await Lara\MysqlDriver::connect(
      setting('DB_WORKFLOW_HOST', setting('DB_HOST', '127.0.0.1')),
      Lara\Environment::integer(
        'DB_WORKFLOW_PORT',
        Lara\Environment::integer('DB_PORT', 3306),
      ),
      $database,
      setting('DB_WORKFLOW_USERNAME', setting('DB_USERNAME', '')),
      setting('DB_WORKFLOW_PASSWORD', setting('DB_PASSWORD', '')),
    );
  } else {
    invariant(
      $driver === 'sqlite',
      'Unknown DB_WORKFLOW_CONNECTION %s',
      $driver,
    );
    invariant(
      $database !== ':memory:',
      'Set a SQLite file for the SQL workflow store',
    );
    $db = await Lara\SqliteDriver::connect($database);
  }
  try {
    $target = await workflowStoreIdentity($db);
    invariant(
      $target !== 'sqlite:',
      'Set a SQLite file for the SQL workflow store',
    );
    if ($db->dialect() === $primary->dialect()) {
      $source = await workflowStoreIdentity($primary);
      invariant(
        $source !== $target,
        'WORKFLOW_STORE=sql requires a separate database',
      );
    }
  } catch (\Throwable $error) {
    await $db->close();
    throw $error;
  }
  return shape('database' => $db, 'name' => $name);
}

async function readReplica(): Awaitable<?Lara\Database> {
  if (setting('DB_CONNECTION', 'sqlite') === 'mysql') {
    $hosts = \HH\Lib\Vec\filter(
      \HH\Lib\Vec\map(
        \HH\Lib\Str\split(setting('DB_READ_HOSTS', ''), ','),
        $host ==> \HH\Lib\Str\trim($host),
      ),
      $host ==> $host !== '',
    );
    if (\HH\Lib\C\is_empty($hosts)) return null;
    return await connect(
      $hosts[\HH\Lib\PseudoRandom\int(0, \HH\Lib\C\count($hosts) - 1)],
    );
  }
  $file = setting('DB_READ_DATABASE', '');
  if ($file === '') return null;
  return await connect(null, $file);
}

function logger(): Lara\Logger {
  return
    Lara\Logger::configured(setting('LOG_DIRECTORY', __DIR__.'/storage/logs'));
}

function application(
  Lara\Database $db,
  ?Lara\Database $reader = null,
  ?WorkflowStoreSelection $workflow = null,
): Lara\Application {
  $connections = new Lara\Connections();
  $connections->add('default', $db, $reader, setting('DB_STICKY', '1') !== '0');
  $logger = logger();
  $packages = packages();
  $debug = Lara\Environment::flag('APP_DEBUG', false);
  $app = Lara\Application::configure(new Lara\ErrorHandler($debug, $logger));
  inertiaErrors(frontendInertia(), $app->errors, $debug);
  $endpoint = setting('OTEL_EXPORTER_OTLP_TRACES_ENDPOINT', '');
  if ($endpoint !== '' || Lara\Environment::flag('LOG_REQUESTS', false))
    $app = $app->withTelemetry(new Lara\Telemetry(
      $logger,
      new Lara\CurlClient(),
      $endpoint,
      setting('OTEL_SERVICE_NAME', 'larahack'),
      (float)setting('TRACE_SAMPLE_RATE', '1'),
    ));
  $trusted = setting('TRUSTED_PROXIES', '');
  if ($trusted !== '') {
    $proxies = new Lara\TrustedProxies(\HH\Lib\Str\split($trusted, ','));
    $app->withMiddleware(($r, $next) ==> $proxies->handle($r, $next));
  }
  if (Lara\Environment::flag('ENCRYPT_COOKIES', false)) {
    $except = setting('COOKIE_ENCRYPT_EXCEPT', '');
    $cookies = new Lara\EncryptCookies(
      Lara\Encrypter::configured(),
      $except === ''
        ? keyset[]
        : keyset(\HH\Lib\Vec\map(
          \HH\Lib\Str\split($except, ','),
          $name ==> \HH\Lib\Str\trim($name),
        )),
    );
    $app->withMiddleware(($r, $next) ==> $cookies->handle($r, $next));
  }
  $rememberLogin = new Lara\RememberLogin($db);
  $app->withMiddleware(($r, $next) ==> $rememberLogin->handle($r, $next));
  $origins = setting('CORS_ORIGINS', '');
  if ($origins !== '') {
    $app->withCors(new Lara\Cors(
      keyset(\HH\Lib\Vec\map(
        \HH\Lib\Str\split($origins, ','),
        $value ==> \HH\Lib\Str\trim($value),
      )),
      keyset['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
      keyset['Content-Type', 'X-CSRF-Token', 'X-XSRF-TOKEN', 'X-Lara-Login'],
      true,
    ));
  }
  $driver = setting('SESSION_DRIVER', 'database');
  invariant(
    $driver === 'database' || $driver === 'redis',
    'Unknown SESSION_DRIVER',
  );
  $store = $driver === 'redis'
    ? new Lara\RedisSessionStore(redis())
    : new Lara\SqlSessionStore($db);
  $sessions =
    new Lara\Sessions($store, Lara\Environment::integer('SESSION_TTL', 7200));

  $app->withServices($services ==> {
    $services->singleton<Lara\Clock>(
      $_ ==> new Lara\Clock(setting('APP_TIMEZONE', 'UTC')),
    );
    $services->singleton<Lara\RateLimiter>($s ==> {
      $driver = setting('RATE_LIMIT_STORE', 'database');
      invariant($driver === 'database' || $driver === 'redis', 'Unknown rate limit store');
      return new Lara\RateLimiter($driver === 'redis' ? redis() : $db, $s->get<Lara\Clock>());
    });
    $services->singleton<Lara\ProcessRunner>($_ ==> new Lara\Processes());
    $services->singleton<Lara\Logger>($_ ==> $logger);
    $services->singleton<Lara\SignedUrls>($s ==> {
      $previous = setting('APP_PREVIOUS_KEYS', '');
      return new Lara\SignedUrls(
        setting('APP_URL', 'http://localhost:8080'),
        setting('APP_KEY', ''),
        $previous === '' ? vec[] : \HH\Lib\Str\split($previous, ','),
        $s->get<Lara\Clock>(),
      );
    });
    $services->singleton<Lara\Encrypter>($_ ==> Lara\Encrypter::configured());
    $services->singleton<Lara\StorageDisks>($_ ==> storageDisks());
    $services->singleton<Lara\StorageDisk>($s ==> storageDisk($s->get<Lara\StorageDisks>()));
    $services->singleton<Lara\Mailer>($_ ==> mailer());
    $services->singleton<Lara\MailDelivery>(
      $s ==> new Lara\MailDelivery(
        () ==> $s->get<Lara\Mailer>(),
        () ==> $s->get<Lara\StorageDisks>(),
        () ==> $s->get<Lara\Encrypter>(),
      ),
    );
    $services->singleton<Lara\Notifications>(
      $s ==> notifications(
        () ==> $s->get<Lara\MailDelivery>(),
        () ==> $s->get<Lara\Encrypter>(),
      ),
    );
    $services->singleton<Lara\QueueConnections>(
      $_ ==> $workflow['connections'] ?? queueConnections(),
    );
    $services->singleton<Lara\WorkflowEvents>(
      $_ ==> workflowEvents($packages, $logger),
    );
    $services->singleton<Lara\JobQueue>(
      $s ==> jobs(
        $db,
        null,
        null,
        false,
        $s->get<Lara\QueueConnections>(),
        $s->get<Lara\WorkflowEvents>(),
        $s->get<Lara\MailDelivery>(),
        $workflow,
        $s->get<Lara\Notifications>(),
      ),
    );
    $services->singleton<Lara\EventBroadcasts>($s ==> {
      $lane = setting('BROADCAST_QUEUE', '');
      $connection = setting('BROADCAST_QUEUE_CONNECTION', '');
      $queue = $lane === '' && $connection === ''
        ? $s->get<Lara\JobQueue>()
        : jobs(
            $db,
            $lane === '' ? null : $lane,
            $connection === '' ? null : $connection,
            false,
            $s->get<Lara\QueueConnections>(),
            $s->get<Lara\WorkflowEvents>(),
            $s->get<Lara\MailDelivery>(),
            $workflow,
            $s->get<Lara\Notifications>(),
          );
      return new Lara\EventBroadcasts(
        $queue,
        $message ==> publishEventBroadcast($db, $logger, $message),
      );
    });
    $services->singleton<Lara\Sessions>($_ ==> $sessions);
    $services->singleton<Lara\BrowserForm>(
      $_ ==> new Lara\BrowserForm($db, '/app', keyset['id', 'name', 'email']),
    );
    $services->singleton<Lara\RedisConnections>($_ ==> redisConnections());
    $services->singleton<Lara\Cache>($s ==> cache($db, $s->get<Lara\RedisConnections>()));
    $services->singleton<Lara\BrowserAuth>(
      $s ==> new Lara\BrowserAuth($s->get<Lara\Database>()),
    );
    $services->singleton<Lara\SessionGuard<BrowserUser>>($s ==> {
      $accounts = new Lara\Accounts($s->get<Lara\Database>());
      return new Lara\SessionGuard<BrowserUser>(
        $s->get<Lara\BrowserAuth>(),
        $identity ==> BrowserUser::find($accounts, $identity),
      );
    });
    $services->singleton<Lara\Connections>($_ ==> $connections);
    $services->singleton<Models\UsersRecords>(
      $s ==> searchableUsers(
        $db,
        $connections->get('default'),
        () ==> $s->get<Lara\JobQueue>(),
      ),
    );
    $services->singleton<Lara\Database>($_ ==> $db);
  })
    ->withRouting(($routes, $services) ==> {
      runtimeRoutes($routes, $services);
      $db = $services->get<Lara\Database>();
      $models = $connections->get('default');
      $routes->get(
        '/up',
        async $_ ==> Lara\Response::json(shape('status' => 'ok')),
      );
      $routes->get('/users', async $r ==> {
        $rows = await Models\Users::query(
          Lara\TracedExecutor::wrap($models, $r->span),
        )->orderBy(#id)
          ->limit(100)
          ->getSummary();
        return Lara\Response::json($rows);
      });
      $routes->getModel(
        '/users/{id}',
        $id ==> Models\Users::find($models, $id),
        async ($_, $user) ==> Lara\Response::json($user),
      );
      $form = $services->get<Lara\BrowserForm>();
      $sessions = $services->get<Lara\Sessions>();
      $routes->group(
        '',
        '',
        vec[
          (Lara\Request $r, Lara\Handler $next) ==>
            $sessions->handle($r, $next),
          (Lara\Request $r, Lara\Handler $next) ==> $form->submit($r, $next),
        ],
        $routes ==> {
          $routes->postForm(
            '/users',
            new CreateUser($db),
            async ($request, $data) ==> {
              $row = await $services->get<Models\UsersRecords>()->create($data);
              if (
                ($request->headers['x-inertia'] ?? '') === 'true' ||
                \HH\Lib\Str\contains(
                  $request->headers['accept'] ?? '',
                  'text/html',
                )
              )
                Lara\Inertia::flash($request, 'notice', 'Person added.');
              return Lara\Response::json($row, 201);
            },
          );
        },
      );
    })
    ->withMiddleware(async ($request, $next) ==> {
      if (
        \HH\Lib\Str\starts_with($request->path, '/account/') &&
        ($request->method === 'GET' || $request->isForm())
      ) return await $sessions->handle($request, $next);
      if ($request->method === 'GET' && ($request->path === '/login' || ($request->path === '/me' && $request->prefers(vec['application/json', 'text/html']) === 'text/html'))) return await $sessions->handle($request, $next);
      if ($request->path === '/logout' && ($request->headers['x-inertia'] ?? '') === 'true')
        return await $sessions->handle($request, $next);
      if (
        ($request->cookies[Lara\Session::COOKIE] ?? '') !== '' &&
        (
          $request->path === '/login' ||
          $request->path === '/logout' ||
          \HH\Lib\Str\starts_with($request->path, '/auth/')
        )
      )
        return await $sessions->handle($request, $next);
      return await $next($request);
    })
    ->withMiddleware(async ($request, $next) ==> {
      $response = await $next($request);
      $response->headers['X-Content-Type-Options'] = 'nosniff';
      return $response;
    });
  $packages->web($app);
  return $app;
}
