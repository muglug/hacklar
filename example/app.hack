namespace App;

use namespace Hacklar;
use namespace App\Models;

type WorkflowStoreSelection = shape(
    'name' => string,
    ?'database' => \Hacklar\Database\Connection,
    ?'driver' => Hacklar\WorkflowDriver,
    ?'connections' => \Hacklar\QueueConnections,
);

function cacheTable(): Hacklar\Sql {
    return Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_cache (id CHAR(64) PRIMARY KEY, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
    );
}

function checkpointTable(): Hacklar\Sql {
    return Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_checkpoints (id CHAR(64) PRIMARY KEY, result TEXT)',
    );
}

function lockTable(): Hacklar\Sql {
    return Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_locks (id CHAR(64) PRIMARY KEY, owner CHAR(48), expires BIGINT NOT NULL)',
    );
}

function migrations(
    Hacklar\Dialect $dialect = Hacklar\Dialect::SQLITE,
): vec<Hacklar\Migration> {
    return \HH\Lib\Vec\concat(
        vec[
            shape(
                'id' => '001_create_users',
                'statements' => vec[Hacklar\Sql::raw(
                    'CREATE TABLE IF NOT EXISTS users (
      id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL,
      email VARCHAR(255) NOT NULL UNIQUE, bio TEXT, score INTEGER NOT NULL DEFAULT 0
    )',
                )],
            ),
            shape(
                'id' => '002_create_posts',
                'statements' => vec[Hacklar\Sql::raw(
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
                    Hacklar\Sql::raw(
                        'CREATE TABLE IF NOT EXISTS lara_jobs (id CHAR(48) PRIMARY KEY, name VARCHAR(160) NOT NULL, payload TEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL)',
                    ),
                ],
            ),
            shape(
                'id' => '004_broadcasts',
                'statements' => vec[
                    $dialect === Hacklar\Dialect::MYSQL
                        ? Hacklar\Sql::raw(
                            'CREATE TABLE IF NOT EXISTS lara_broadcasts (id BIGINT PRIMARY KEY AUTO_INCREMENT, channel VARCHAR(190) NOT NULL, message TEXT NOT NULL, INDEX(channel,id))',
                        )
                        : Hacklar\Sql::raw(
                            'CREATE TABLE IF NOT EXISTS lara_broadcasts (id INTEGER PRIMARY KEY, channel VARCHAR(190) NOT NULL, message TEXT NOT NULL)',
                        ),
                ],
            ),
            shape(
                'id' => '005_limits',
                'statements' => vec[Hacklar\Sql::raw(
                    'CREATE TABLE IF NOT EXISTS lara_limits (id CHAR(64) PRIMARY KEY, window_start BIGINT NOT NULL, hits BIGINT NOT NULL)',
                )],
            ),
            shape(
                'id' => '006_work',
                'statements' => vec[
                    checkpointTable(),
                    Hacklar\Sql::raw(
                        'CREATE TABLE IF NOT EXISTS lara_schedule (id CHAR(64) PRIMARY KEY, last_slot BIGINT NOT NULL)',
                    ),
                ],
            ),
            shape(
                'id' => '007_follows',
                'statements' => vec[Hacklar\Sql::raw(
                    'CREATE TABLE IF NOT EXISTS follows (follower_id BIGINT NOT NULL, followed_id BIGINT NOT NULL, PRIMARY KEY (follower_id, followed_id), FOREIGN KEY (follower_id) REFERENCES users(id), FOREIGN KEY (followed_id) REFERENCES users(id))',
                )],
            ),
            shape(
                'id' => '008_accounts',
                'statements' => vec[
                    Hacklar\Sql::raw(
                        'CREATE TABLE IF NOT EXISTS lara_accounts (id CHAR(64) PRIMARY KEY, password_hash VARCHAR(255), token_hash CHAR(64), expires BIGINT)',
                    ),
                    Hacklar\Sql::raw(
                        'CREATE TABLE IF NOT EXISTS lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
                    ),
                ],
            ),
            shape(
                'id' => '009_features_locks',
                'statements' => vec[
                    Hacklar\Sql::raw(
                        'CREATE TABLE IF NOT EXISTS lara_features (id CHAR(64) PRIMARY KEY, enabled INTEGER NOT NULL)',
                    ),
                    lockTable(),
                ],
            ),
            shape(
                'id' => '010_oauth',
                'statements' => vec[Hacklar\Sql::raw(
                    'CREATE TABLE IF NOT EXISTS lara_oauth_states (id CHAR(64) PRIMARY KEY, verifier CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
                )],
            ),
        ],
        Migrations\registered($dialect),
        packages()->migrations($dialect),
    );
}

function workflowMigrations(Hacklar\Dialect $dialect): vec<Hacklar\Migration> {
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
    return \Hacklar\Support\Env::get($name, $fallback);
}

function redis(
    ?string $prefix = null,
    string $name = 'default',
): Hacklar\Redis {
    invariant(
        $name === 'default' || $name === 'cache',
        'Unknown example Redis connection',
    );
    $database = \Hacklar\Support\Env::integer('REDIS_DB', 0);
    $url = setting('REDIS_URL', '');
    $cluster = setting('REDIS_CLUSTER', '');
    if ($name === 'cache') {
        $database = \Hacklar\Support\Env::integer('REDIS_CACHE_DB', $database);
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
        return Hacklar\Redis::cluster($seeds, $prefix);
    }
    if ($url !== '') return Hacklar\Redis::fromUrl($url, $database, $prefix);
    return new Hacklar\Redis(
        setting('REDIS_HOST', '127.0.0.1'),
        \Hacklar\Support\Env::integer('REDIS_PORT', 6379),
        setting('REDIS_PASSWORD', ''),
        setting('REDIS_USERNAME', ''),
        $database,
        $prefix,
    );
}

function redisConnections(): \Hacklar\Redis\RedisManager {
    $connections = new \Hacklar\Redis\RedisManager(redis());
    $connections->add('cache', redis(null, 'cache'));
    return $connections;
}

function cache(
    \Hacklar\Database\Connection $db,
    ?\Hacklar\Redis\RedisManager $redis = null,
): \Hacklar\Cache\Repository {
    $store = setting('CACHE_STORE', 'database');
    invariant(
        \HH\Lib\C\contains(keyset['database', 'redis', 'failover'], $store),
        'Unknown CACHE_STORE',
    );
    if ($store === 'database') return new \Hacklar\Cache\Repository($db);
    $connection =
        $redis is null ? redis(null, 'cache') : $redis->connection('cache');
    return $store === 'failover'
        ? new \Hacklar\Cache\Repository(
            $connection,
            'lara_cache',
            vec[new \Hacklar\Cache\Repository($db)],
        )
        : new \Hacklar\Cache\Repository($connection);
}

async function connect(
    ?string $host = null,
    ?string $file = null,
): Awaitable<\Hacklar\Database\Connection> {
    $driver = setting('DB_CONNECTION', 'sqlite');
    if ($driver === 'mysql') {
        return await \Hacklar\Database\Connectors\MySqlConnector::connect(
            $host ?? setting('DB_HOST', '127.0.0.1'),
            \Hacklar\Support\Env::integer('DB_PORT', 3306),
            setting('DB_DATABASE', 'larahack'),
            setting('DB_USERNAME', ''),
            setting('DB_PASSWORD', ''),
        );
    }
    invariant($driver === 'sqlite', 'Unknown DB_CONNECTION %s', $driver);
    return await \Hacklar\Database\Connectors\SQLiteConnector::connect(
        $file ?? setting('DB_DATABASE', __DIR__.'/app.sqlite'),
    );
}

async function workflowStoreIdentity(
    \Hacklar\Database\Connection $db,
): Awaitable<string> {
    if ($db->dialect() === Hacklar\Dialect::MYSQL) {
        $rows = (
            await $db->execute(Hacklar\Sql::raw(
                'SELECT @@server_uuid AS server_id, DATABASE() AS db_name',
            ))
        )['rows'];
        return 'mysql:'.
            (($rows[0]['server_id'] ?? null) as string).
            ':'.
            (($rows[0]['db_name'] ?? null) as string);
    }
    $rows = (
        await $db->execute(Hacklar\Sql::raw('PRAGMA database_list'))
    )['rows'];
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
    \Hacklar\Database\Connection $primary,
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
    \Hacklar\Queue\QueueManager::validateName($name);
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
        $db = await \Hacklar\Database\Connectors\MySqlConnector::connect(
            setting('DB_WORKFLOW_HOST', setting('DB_HOST', '127.0.0.1')),
            \Hacklar\Support\Env::integer(
                'DB_WORKFLOW_PORT',
                \Hacklar\Support\Env::integer('DB_PORT', 3306),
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
        $db = await \Hacklar\Database\Connectors\SQLiteConnector::connect(
            $database,
        );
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

async function readReplica(): Awaitable<?\Hacklar\Database\Connection> {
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

function logger(): \Hacklar\Log\Logger {
    return \Hacklar\Log\Logger::configured(
        setting('LOG_DIRECTORY', __DIR__.'/storage/logs'),
    );
}

function application(
    \Hacklar\Database\Connection $db,
    ?\Hacklar\Database\Connection $reader = null,
    ?WorkflowStoreSelection $workflow = null,
): \Hacklar\Foundation\Application {
    $connections = new \Hacklar\Database\DatabaseManager();
    $connections->add(
        'default',
        $db,
        $reader,
        setting('DB_STICKY', '1') !== '0',
    );
    $logger = logger();
    $packages = packages();
    $debug = \Hacklar\Support\Env::flag('APP_DEBUG', false);
    $errors = new \Hacklar\Foundation\Exceptions\Handler($debug, $logger);
    $builder =
        \Hacklar\Foundation\Application::configure(\dirname(__DIR__), $errors);
    inertiaErrors(frontendInertia(), $errors, $debug);
    $endpoint = setting('OTEL_EXPORTER_OTLP_TRACES_ENDPOINT', '');
    if ($endpoint !== '' || \Hacklar\Support\Env::flag('LOG_REQUESTS', false))
        $builder->withTelemetry(new Hacklar\Telemetry(
            $logger,
            new Hacklar\CurlClient(),
            $endpoint,
            setting('OTEL_SERVICE_NAME', 'larahack'),
            (float)setting('TRACE_SAMPLE_RATE', '1'),
        ));
    $trusted = setting('TRUSTED_PROXIES', '');
    if ($trusted !== '') {
        $proxies = new \Hacklar\Http\Middleware\TrustProxies(
            \HH\Lib\Str\split($trusted, ','),
        );
        $builder->withMiddleware(($r, $next) ==> $proxies->handle($r, $next));
    }
    $sessionDriver = setting('SESSION_DRIVER', 'database');
    if (\Hacklar\Support\Env::flag('ENCRYPT_COOKIES', false)) {
        $except = setting('COOKIE_ENCRYPT_EXCEPT', '');
        $cookies = new \Hacklar\Cookie\Middleware\EncryptCookies(
            \Hacklar\EncryptionConfig::configured(),
            keyset[],
            $sessionDriver === 'cookie'
                ? \Hacklar\Session\CookieSessionHandler::isPayloadCookieName<>
                : null,
        );
        if ($except !== '')
            $cookies->disableFor(\HH\Lib\Vec\map(
                \HH\Lib\Str\split($except, ','),
                $name ==> \HH\Lib\Str\trim($name),
            ));
        $builder->withMiddleware(($r, $next) ==> $cookies->handle($r, $next));
    }
    $rememberLogin = new Hacklar\RememberLogin($db);
    $builder->withMiddleware(($r, $next) ==> $rememberLogin->handle($r, $next));
    $origins = setting('CORS_ORIGINS', '');
    if ($origins !== '') {
        $builder->withCors(new \Hacklar\Http\Middleware\HandleCors(
            keyset(\HH\Lib\Vec\map(
                \HH\Lib\Str\split($origins, ','),
                $value ==> \HH\Lib\Str\trim($value),
            )),
            keyset['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
            keyset[
                'Content-Type',
                'X-CSRF-Token',
                'X-XSRF-TOKEN',
                'X-Lara-Login',
            ],
            true,
        ));
    }
    $builder->withServices($services ==> {
        $services->singleton<Hacklar\Clock>(
            $_ ==> new Hacklar\Clock(setting('APP_TIMEZONE', 'UTC')),
        );
        $services->bind<\Hacklar\Session\FileSessionHandler>($s ==> {
            $configured = setting('SESSION_DIRECTORY', '');
            $directory = $configured === '' ? null : \realpath($configured);
            $public = \realpath(__DIR__.'/public');
            invariant(
                $directory is string &&
                    $public is string &&
                    $directory !== $public &&
                    !\HH\Lib\Str\starts_with($directory, $public.'/'),
                'SESSION_DIRECTORY must be an existing directory outside the public root',
            );
            return new \Hacklar\Session\FileSessionHandler($directory, $s->get<Hacklar\Clock>());
        });
        $sessionLockStore = setting('SESSION_BLOCK_STORE', '');
        $sessionSameSite = setting('SESSION_SAME_SITE', 'lax');
        $services->singleton<\Hacklar\Session\SessionManager>(
            $s ==> new \Hacklar\Session\SessionManager(
                $s,
                $sessionDriver,
                $s->get<Hacklar\Clock>(),
                shape(
                    'cookie' => setting('SESSION_COOKIE', \Hacklar\Session\Store::COOKIE),
                    'serialization' => Hacklar\SessionSerialization::assert(setting('SESSION_SERIALIZATION', 'php')),
                    'encrypt' => \Hacklar\Support\Env::flag('SESSION_ENCRYPT', false),
                    'redis_connection' => setting('SESSION_REDIS_CONNECTION', 'default'),
                    'database_metadata' => \Hacklar\Support\Env::flag('SESSION_DATABASE_METADATA', false),
                    'cookie_options' => shape(
                        'path' => setting('SESSION_PATH', '/'),
                        'domain' => setting('SESSION_DOMAIN', ''),
                        'secure' => \Hacklar\Support\Env::flag('SESSION_SECURE_COOKIE', true),
                        'http_only' => \Hacklar\Support\Env::flag('SESSION_HTTP_ONLY', true),
                        'same_site' => $sessionSameSite === ''
                            ? null
                            : Hacklar\SameSite::assert(\HH\Lib\Str\capitalize(\HH\Lib\Str\lowercase($sessionSameSite))),
                        'partitioned' => \Hacklar\Support\Env::flag('SESSION_PARTITIONED_COOKIE', false),
                    ),
                    'expire_on_close' => \Hacklar\Support\Env::flag('SESSION_EXPIRE_ON_CLOSE', true),
                    'lottery' => tuple(
                        \Hacklar\Support\Env::integer('SESSION_GC_CHANCES', 0),
                        \Hacklar\Support\Env::integer('SESSION_GC_OUT_OF', 100),
                    ),
                    'block' => \Hacklar\Support\Env::flag('SESSION_BLOCK', false),
                    'block_store' => $sessionLockStore === '' ? null : $sessionLockStore,
                    'block_lock_seconds' => \Hacklar\Support\Env::integer('SESSION_BLOCK_LOCK_SECONDS', 10),
                    'block_wait_seconds' => \Hacklar\Support\Env::integer('SESSION_BLOCK_WAIT_SECONDS', 10),
                ),
            ),
        );
        $services->singleton<\Hacklar\Session\Middleware\StartSession>(
            $s ==> new \Hacklar\Session\Middleware\StartSession(
                $s->get<\Hacklar\Session\SessionManager>(),
                \Hacklar\Support\Env::integer('SESSION_TTL', 7200),
                $driver ==> {
                    $store = $driver ?? setting('CACHE_STORE', 'database');
                    invariant(
                        $store === 'database' || $store === 'redis',
                        'Session blocking needs a database or Redis lock store',
                    );
                    return $store === 'database'
                        ? $db
                        : $s->get<\Hacklar\Redis\RedisManager>()->connection('cache');
                },
            ),
        );
        $services->singleton<\Hacklar\RateLimiter>($s ==> {
            $driver = setting('RATE_LIMIT_STORE', 'database');
            invariant($driver === 'database' || $driver === 'redis', 'Unknown rate limit store');
            return new \Hacklar\RateLimiter($driver === 'redis' ? redis() : $db, $s->get<Hacklar\Clock>());
        });
        $services->singleton<\Hacklar\Cache\RateLimiter>(
            $s ==> new \Hacklar\Cache\RateLimiter(
                $s->get<\Hacklar\Cache\Repository>(),
                $s->get<Hacklar\Clock>(),
            ),
        );
        $services->singleton<Hacklar\ProcessRunner>($_ ==> new \Hacklar\Process\Factory());
        $services->singleton<\Hacklar\Http\Client\Factory>($_ ==> new \Hacklar\Http\Client\Factory());
        $services->singleton<\Hacklar\Log\Logger>($_ ==> $logger);
        $services->singleton<\Hacklar\Routing\UrlGenerator>($s ==> {
            $previous = setting('APP_PREVIOUS_KEYS', '');
            $urls = new \Hacklar\Routing\UrlGenerator(
                setting('APP_URL', 'http://localhost:8080'),
                setting('APP_KEY', ''),
                $previous === '' ? vec[] : \HH\Lib\Str\split($previous, ','),
                $s->get<Hacklar\Clock>(),
            );
            $urls->useAssetOrigin(setting('ASSET_URL', ''));
            return $urls;
        });
        $services->singleton<\Hacklar\Encryption\Encrypter>($_ ==> \Hacklar\EncryptionConfig::configured());
        $services->bind<\Hacklar\Contracts\Encryption\Encrypter>(
            $s ==> $s->get<\Hacklar\Encryption\Encrypter>(),
        );
        $services->singleton<\Hacklar\Filesystem\FilesystemManager>($_ ==> storageDisks());
        $services->singleton<Hacklar\StorageDisk>($s ==> storageDisk($s->get<\Hacklar\Filesystem\FilesystemManager>()));
        $services->singleton<Hacklar\Mailer>($_ ==> mailer());
        $services->singleton<Hacklar\MailDelivery>(
            $s ==> new Hacklar\MailDelivery(
                () ==> $s->get<Hacklar\Mailer>(),
                () ==> $s->get<\Hacklar\Filesystem\FilesystemManager>(),
                () ==> $s->get<\Hacklar\Encryption\Encrypter>(),
            ),
        );
        $services->singleton<\Hacklar\Notifications\ChannelManager>(
            $s ==> notifications(
                () ==> $s->get<Hacklar\MailDelivery>(),
                () ==> $s->get<\Hacklar\Encryption\Encrypter>(),
            ),
        );
        $services->singleton<\Hacklar\QueueConnections>(
            $_ ==> $workflow['connections'] ?? queueConnections(),
        );
        $services->singleton<Hacklar\QueuePauseEvents>(
            $_ ==> new Hacklar\QueuePauseEvents(),
        );
        $services->singleton<Hacklar\WorkerEvents>(
            $_ ==> new Hacklar\WorkerEvents(),
        );
        $services->singleton<\Hacklar\Queue\QueueManager>(
            $s ==> $s->get<\Hacklar\QueueConnections>()
                ->manager()
                ->usePauseState(
                    new Hacklar\QueuePauseState($db, $s->get<Hacklar\Clock>()),
                    $s->get<Hacklar\QueuePauseEvents>()->dispatcher,
                ),
        );
        $services->singleton<Hacklar\WorkflowEvents>(
            $_ ==> workflowEvents($packages, $logger),
        );
        $openJobs = (
            \Hacklar\Container\Container $s,
            ?string $connection,
            ?string $lane,
        ) ==> jobs(
            $db,
            $lane,
            $connection,
            false,
            $s->get<\Hacklar\QueueConnections>(),
            $s->get<\Hacklar\WorkflowEvents>(),
            $s->get<\Hacklar\MailDelivery>(),
            $workflow,
            $s->get<\Hacklar\Notifications\ChannelManager>(),
        )->withDeliveryEvents($s->get<Hacklar\WorkerEvents>()->dispatcher);
        $services->singleton<Hacklar\JobQueue>(
            $s ==> $openJobs($s, null, null),
        );
        $resolveJobs = (
            \Hacklar\Container\Container $s,
            ?string $connection,
            ?string $lane,
        ) ==> $connection is null && $lane is null
            ? $s->get<Hacklar\JobQueue>()
            : $openJobs($s, $connection, $lane);
        $services->singleton<\Hacklar\Bus\Dispatcher>(
            $s ==> new \Hacklar\Bus\Dispatcher(
                ($connection, $lane) ==> $resolveJobs($s, $connection, $lane),
            ),
        );
        $services->bind<\Hacklar\Contracts\Bus\Dispatcher>(
            $s ==> $s->get<\Hacklar\Bus\Dispatcher>(),
        );
        $services->bind<\Hacklar\Contracts\Bus\QueueingDispatcher>(
            $s ==> $s->get<\Hacklar\Bus\Dispatcher>(),
        );
        $services->singleton<Hacklar\EventBroadcasts>($s ==> {
            $lane = setting('BROADCAST_QUEUE', '');
            $connection = setting('BROADCAST_QUEUE_CONNECTION', '');
            $queue = $resolveJobs(
                $s,
                $connection === '' ? null : $connection,
                $lane === '' ? null : $lane,
            );
            return new Hacklar\EventBroadcasts(
                $queue,
                $message ==> publishEventBroadcast($db, $logger, $message),
            );
        });
        $services->singleton<Hacklar\BrowserForm>(
            $_ ==> new Hacklar\BrowserForm($db, '/app', keyset['id', 'name', 'email']),
        );
        $services->singleton<\Hacklar\Redis\RedisManager>($_ ==> redisConnections());
        $services->singleton<\Hacklar\Cache\Repository>($s ==> cache($db, $s->get<\Hacklar\Redis\RedisManager>()));
        $services->singleton<Hacklar\BrowserAuth>(
            $s ==> new Hacklar\BrowserAuth($s->get<\Hacklar\Database\Connection>()),
        );
        $services->singleton<\Hacklar\Auth\SessionGuard<BrowserUser>>($s ==> {
            $accounts = new Hacklar\Accounts($s->get<\Hacklar\Database\Connection>());
            return new \Hacklar\Auth\SessionGuard<BrowserUser>(
                $s->get<Hacklar\BrowserAuth>(),
                $identity ==> BrowserUser::find($accounts, $identity),
            );
        });
        $services->singleton<\Hacklar\Database\DatabaseManager>($_ ==> $connections);
        $services->singleton<Models\UsersRecords>(
            $s ==> searchableUsers(
                $db,
                $connections->connection('default'),
                () ==> $s->get<Hacklar\JobQueue>(),
            ),
        );
        $services->singleton<\Hacklar\Database\Connection>($_ ==> $db);
    })
        ->withRouting(null, shape('web' => \App\Routes\web<>))
        ->withRouting(($routes, $services) ==> {
            runtimeRoutes($routes, $services);
            $db = $services->get<\Hacklar\Database\Connection>();
            $models = $connections->connection('default');
            $routes->get('/users', async $r ==> {
                $rows = await Models\Users::query(
                    Hacklar\TracedExecutor::wrap($models, $r->span),
                )->orderBy(#id)
                    ->limit(100)
                    ->getSummary();
                return \Hacklar\Http\Response::json($rows);
            });
            $routes->getModel(
                '/users/{id}',
                $id ==> Models\Users::find($models, $id),
                async ($_, $user) ==> \Hacklar\Http\Response::json($user->toRow()),
            );
            $form = $services->get<Hacklar\BrowserForm>();
            $sessions = $services->get<\Hacklar\Session\Middleware\StartSession>();
            $routes->group(
                '',
                '',
                vec[
                    (\Hacklar\Http\Request $r, Hacklar\Handler $next) ==>
                        $sessions->handle($r, $next),
                    (\Hacklar\Http\Request $r, Hacklar\Handler $next) ==> $form->submit($r, $next),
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
                                Hacklar\Inertia::flash($request, 'notice', 'Person added.');
                            return \Hacklar\Http\Response::json($row, 201);
                        },
                    );
                },
            );
        });
    $app = $builder->create();
    $sessions = $app->service<\Hacklar\Session\Middleware\StartSession>();
    $sessionConfig =
        $app->service<\Hacklar\Session\SessionManager>()->getSessionConfig();
    $sessionCookie = $sessionConfig['cookie'] ?? \Hacklar\Session\Store::COOKIE;
    $builder->withMiddleware(async ($request, $next) ==> {
        if (
            \HH\Lib\Str\starts_with($request->path, '/account/') &&
            ($request->method === 'GET' || $request->isForm())
        ) return await $sessions->handle($request, $next);
        if (
            $request->method === 'GET' &&
            (
                $request->path === '/login' ||
                (
                    $request->path === '/me' &&
                    $request->prefers(vec['application/json', 'text/html']) ===
                        'text/html'
                )
            )
        ) return await $sessions->handle($request, $next);
        if (
            $request->path === '/logout' &&
            ($request->headers['x-inertia'] ?? '') === 'true'
        )
            return await $sessions->handle($request, $next);
        if (
            ($request->cookies[$sessionCookie] ?? '') !== '' &&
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
