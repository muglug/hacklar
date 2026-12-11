namespace App;

use namespace Hacklar;
use namespace App\Models;

type WorkflowStoreSelection = shape(
    'name' => string,
    ?'database' => \Illuminate\Database\Connection,
    ?'driver' => \Laravel\Workflow\WorkflowDriver,
    ?'connections' => \Hacklar\QueueConnections,
);

// Laravel's cache table (its cache.stub migration).
function cacheTable(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    if ($dialect === Hacklar\Dialect::MYSQL) {
        return vec[
            Hacklar\Sql::raw('CREATE TABLE IF NOT EXISTS cache (')
                ->then(Hacklar\Sql::identifier('key'))
                ->then(Hacklar\Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, value MEDIUMTEXT NOT NULL, expiration BIGINT NOT NULL, INDEX cache_expiration_index (expiration))',
                )),
        ];
    }
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS cache ("key" VARCHAR(255) NOT NULL PRIMARY KEY, value TEXT NOT NULL, expiration BIGINT NOT NULL)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS cache_expiration_index ON cache (expiration)',
        ),
    ];
}

function checkpointTable(): Hacklar\Sql {
    return Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_checkpoints (id CHAR(64) PRIMARY KEY, result TEXT)',
    );
}

// Laravel's cache_locks table (its cache.stub migration).
function lockTable(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    if ($dialect === Hacklar\Dialect::MYSQL) {
        return vec[
            Hacklar\Sql::raw('CREATE TABLE IF NOT EXISTS cache_locks (')
                ->then(Hacklar\Sql::identifier('key'))
                ->then(Hacklar\Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL, INDEX cache_locks_expiration_index (expiration))',
                )),
        ];
    }
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS cache_locks ("key" VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS cache_locks_expiration_index ON cache_locks (expiration)',
        ),
    ];
}

function migrations(
    Hacklar\Dialect $dialect = Hacklar\Dialect::SQLITE,
): vec<\HackCompat\Migration> {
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
                'statements' => \HH\Lib\Vec\concat(
                    cacheTable($dialect),
                    vec[
                        Hacklar\Sql::raw(
                            'CREATE TABLE IF NOT EXISTS lara_jobs (id CHAR(48) PRIMARY KEY, name VARCHAR(160) NOT NULL, payload TEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL)',
                        ),
                    ],
                ),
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
                'id' => '006_work',
                'statements' => vec[
                    checkpointTable(),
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
                'statements' => \HH\Lib\Vec\concat(
                    vec[Hacklar\Sql::raw(
                        'CREATE TABLE IF NOT EXISTS lara_features (id CHAR(64) PRIMARY KEY, enabled INTEGER NOT NULL)',
                    )],
                    lockTable($dialect),
                ),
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

function workflowMigrations(
    Hacklar\Dialect $dialect,
): vec<\HackCompat\Migration> {
    $migrations = vec[shape(
        'id' => 'workflow_runtime',
        'statements' => \HH\Lib\Vec\concat(
            cacheTable($dialect),
            vec[checkpointTable()],
            lockTable($dialect),
        ),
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
    return \Illuminate\Support\Env::get($name, $fallback);
}

function redis(
    ?string $prefix = null,
    string $name = 'default',
): \Illuminate\Redis\Connections\Connection {
    invariant(
        $name === 'default' || $name === 'cache',
        'Unknown example Redis connection',
    );
    $database = \Illuminate\Support\Env::integer('REDIS_DB', 0);
    $url = setting('REDIS_URL', '');
    $cluster = setting('REDIS_CLUSTER', '');
    if ($name === 'cache') {
        $database =
            \Illuminate\Support\Env::integer('REDIS_CACHE_DB', $database);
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
        return
            \Illuminate\Redis\Connections\Connection::cluster($seeds, $prefix);
    }
    if ($url !== '')
        return \Illuminate\Redis\Connections\Connection::fromUrl(
            $url,
            $database,
            $prefix,
        );
    return new \Illuminate\Redis\Connections\Connection(
        setting('REDIS_HOST', '127.0.0.1'),
        \Illuminate\Support\Env::integer('REDIS_PORT', 6379),
        setting('REDIS_PASSWORD', ''),
        setting('REDIS_USERNAME', ''),
        $database,
        $prefix,
    );
}

function redisConnections(): \Illuminate\Redis\RedisManager {
    $connections = new \Illuminate\Redis\RedisManager(redis());
    $connections->add('cache', redis(null, 'cache'));
    return $connections;
}

// The cache stores, as Laravel's config/cache.php describes them: the
// database store, the Redis store on the cache connection, and a failover
// store that tries Redis and then the database.
function cacheManager(
    \Illuminate\Database\Connection $db,
    ?\Illuminate\Redis\RedisManager $redis = null,
): \Illuminate\Cache\CacheManager {
    $store = setting('CACHE_STORE', 'database');
    invariant(
        \HH\Lib\C\contains(keyset['database', 'redis', 'failover'], $store),
        'Unknown CACHE_STORE',
    );
    $services = new \Illuminate\Container\Container();
    $services->instance<\Illuminate\Database\Connection>($db);
    $services->instance<\Illuminate\Redis\RedisManager>(
        $redis ?? redisConnections(),
    );
    return new \Illuminate\Cache\CacheManager($services, shape(
        'default' => $store,
        'stores' => dict[
            'database' => shape('driver' => 'database', 'table' => 'cache'),
            'redis' => shape(
                'driver' => 'redis',
                'connection' => 'cache',
                'prefix' => 'cache:',
            ),
            'failover' => shape(
                'driver' => 'failover',
                'stores' => vec['redis', 'database'],
            ),
        ],
    ));
}

function cache(
    \Illuminate\Database\Connection $db,
): \Illuminate\Cache\Repository {
    return cacheManager($db)->store();
}

async function connect(
    ?string $host = null,
    ?string $file = null,
): Awaitable<\Illuminate\Database\Connection> {
    $driver = setting('DB_CONNECTION', 'sqlite');
    if ($driver === 'mysql') {
        return await \Illuminate\Database\Connectors\MySqlConnector::open(
            $host ?? setting('DB_HOST', '127.0.0.1'),
            \Illuminate\Support\Env::integer('DB_PORT', 3306),
            setting('DB_DATABASE', 'larahack'),
            setting('DB_USERNAME', ''),
            setting('DB_PASSWORD', ''),
        );
    }
    invariant($driver === 'sqlite', 'Unknown DB_CONNECTION %s', $driver);
    return await \Illuminate\Database\Connectors\SQLiteConnector::open(
        $file ?? setting('DB_DATABASE', __DIR__.'/app.sqlite'),
    );
}

async function workflowStoreIdentity(
    \Illuminate\Database\Connection $db,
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
    \Illuminate\Database\Connection $primary,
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
    \Illuminate\Queue\QueueManager::validateName($name);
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
        $db = await \Illuminate\Database\Connectors\MySqlConnector::open(
            setting('DB_WORKFLOW_HOST', setting('DB_HOST', '127.0.0.1')),
            \Illuminate\Support\Env::integer(
                'DB_WORKFLOW_PORT',
                \Illuminate\Support\Env::integer('DB_PORT', 3306),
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
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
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

async function readReplica(): Awaitable<?\Illuminate\Database\Connection> {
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

function logger(): \Illuminate\Log\Logger {
    return \Illuminate\Log\Logger::configured(
        setting('LOG_DIRECTORY', __DIR__.'/storage/logs'),
    );
}

function application(
    \Illuminate\Database\Connection $db,
    ?\Illuminate\Database\Connection $reader = null,
    ?WorkflowStoreSelection $workflow = null,
): \Illuminate\Foundation\Application {
    $connections = new \Illuminate\Database\DatabaseManager();
    $connections->add(
        'default',
        $db,
        $reader,
        setting('DB_STICKY', '1') !== '0',
    );
    $logger = logger();
    $packages = packages();
    $debug = \Illuminate\Support\Env::flag('APP_DEBUG', false);
    $errors = new \Illuminate\Foundation\Exceptions\Handler($debug, $logger);
    $builder = \Illuminate\Foundation\Application::configure(
        \dirname(__DIR__),
        $errors,
    );
    inertiaErrors(frontendInertia(), $errors, $debug);
    $endpoint = setting('OTEL_EXPORTER_OTLP_TRACES_ENDPOINT', '');
    if (
        $endpoint !== '' || \Illuminate\Support\Env::flag('LOG_REQUESTS', false)
    )
        $builder->withTelemetry(new \Laravel\Tracing\Telemetry(
            $logger,
            new Hacklar\CurlClient(),
            $endpoint,
            setting('OTEL_SERVICE_NAME', 'larahack'),
            (float)setting('TRACE_SAMPLE_RATE', '1'),
        ));
    $trusted = setting('TRUSTED_PROXIES', '');
    if ($trusted !== '') {
        $proxies = new \Illuminate\Http\Middleware\TrustProxies(
            \HH\Lib\Str\split($trusted, ','),
        );
        $builder->withMiddleware(($r, $next) ==> $proxies->handle($r, $next));
    }
    $sessionDriver = setting('SESSION_DRIVER', 'database');
    if (\Illuminate\Support\Env::flag('ENCRYPT_COOKIES', false)) {
        $except = setting('COOKIE_ENCRYPT_EXCEPT', '');
        $cookies = new \Illuminate\Cookie\Middleware\EncryptCookies(
            \Hacklar\EncryptionConfig::configured(),
            keyset[],
            $sessionDriver === 'cookie'
                ? \Illuminate\Session\CookieSessionHandler::isPayloadCookieName<>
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
        $builder->withCors(new \Illuminate\Http\Middleware\HandleCors(shape(
            'paths' => vec['*'],
            'allowed_origins' => \HH\Lib\Vec\map(
                \HH\Lib\Str\split($origins, ','),
                $value ==> \HH\Lib\Str\trim($value),
            ),
            'allowed_methods' => vec['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
            'allowed_headers' => vec[
                'Content-Type',
                'X-CSRF-Token',
                'X-XSRF-TOKEN',
                'X-Lara-Login',
            ],
            'supports_credentials' => true,
        )));
    }
    $builder->withServices($services ==> {
        $services->singleton<Hacklar\Clock>(
            $_ ==> new Hacklar\Clock(setting('APP_TIMEZONE', 'UTC')),
        );
        // The file driver's directory must exist outside the public root.
        $sessionFiles = () ==> {
            $configured = setting('SESSION_DIRECTORY', '');
            if ($configured === '') return null;
            $directory = \realpath($configured);
            $public = \realpath(__DIR__.'/public');
            invariant(
                $directory is string &&
                    $public is string &&
                    \is_dir($directory) &&
                    $directory !== $public &&
                    !\HH\Lib\Str\starts_with($directory, $public.'/'),
                'SESSION_DIRECTORY must be an existing directory outside the public root',
            );
            return $directory;
        };
        $sessionLockStore = setting('SESSION_BLOCK_STORE', '');
        $sessionSameSite = setting('SESSION_SAME_SITE', 'lax');
        $services->singleton<\Illuminate\Session\SessionManager>(
            $s ==> new \Illuminate\Session\SessionManager(
                $s,
                $sessionDriver,
                $s->get<Hacklar\Clock>(),
                shape(
                    'lifetime' => \Illuminate\Support\Env::integer('SESSION_LIFETIME', 120),
                    'files' => $sessionFiles() ?? '',
                    'cookie' => setting('SESSION_COOKIE', \Illuminate\Session\Store::COOKIE),
                    'serialization' => Hacklar\SessionSerialization::assert(setting('SESSION_SERIALIZATION', 'php')),
                    'encrypt' => \Illuminate\Support\Env::flag('SESSION_ENCRYPT', false),
                    'redis_connection' => setting('SESSION_REDIS_CONNECTION', 'default'),
                    'database_metadata' => \Illuminate\Support\Env::flag('SESSION_DATABASE_METADATA', false),
                    'cookie_options' => shape(
                        'path' => setting('SESSION_PATH', '/'),
                        'domain' => setting('SESSION_DOMAIN', ''),
                        'secure' => \Illuminate\Support\Env::flag('SESSION_SECURE_COOKIE', true),
                        'http_only' => \Illuminate\Support\Env::flag('SESSION_HTTP_ONLY', true),
                        'same_site' => $sessionSameSite === ''
                            ? null
                            : Hacklar\SameSite::assert(\HH\Lib\Str\capitalize(\HH\Lib\Str\lowercase($sessionSameSite))),
                        'partitioned' => \Illuminate\Support\Env::flag('SESSION_PARTITIONED_COOKIE', false),
                    ),
                    'expire_on_close' => \Illuminate\Support\Env::flag('SESSION_EXPIRE_ON_CLOSE', true),
                    'lottery' => tuple(
                        \Illuminate\Support\Env::integer('SESSION_GC_CHANCES', 0),
                        \Illuminate\Support\Env::integer('SESSION_GC_OUT_OF', 100),
                    ),
                    'block' => \Illuminate\Support\Env::flag('SESSION_BLOCK', false),
                    'block_store' => $sessionLockStore === '' ? null : $sessionLockStore,
                    'block_lock_seconds' => \Illuminate\Support\Env::integer('SESSION_BLOCK_LOCK_SECONDS', 10),
                    'block_wait_seconds' => \Illuminate\Support\Env::integer('SESSION_BLOCK_WAIT_SECONDS', 10),
                ),
            ),
        );
        $services->singleton<\Illuminate\Session\Middleware\StartSession>(
            $s ==> new \Illuminate\Session\Middleware\StartSession(
                $s->get<\Illuminate\Session\SessionManager>(),
                $driver ==> $s->get<\Illuminate\Cache\CacheManager>()->driver($driver),
            ),
        );
        $services->singleton<\Illuminate\Cache\RateLimiter>(
            $s ==> new \Illuminate\Cache\RateLimiter(
                $s->get<\Illuminate\Cache\Repository>(),
                $s->get<Hacklar\Clock>(),
            ),
        );
        $services->singleton<\Illuminate\Process\Factory>($_ ==> new \Illuminate\Process\Factory());
        $services->singleton<\Illuminate\Http\Client\Factory>($_ ==> new \Illuminate\Http\Client\Factory());
        $services->singleton<\Illuminate\Log\Logger>($_ ==> $logger);
        $services->singleton<\Illuminate\Routing\UrlGenerator>($s ==> {
            $previous = setting('APP_PREVIOUS_KEYS', '');
            $urls = new \Illuminate\Routing\UrlGenerator(
                setting('APP_URL', 'http://localhost:8080'),
                setting('APP_KEY', ''),
                $previous === '' ? vec[] : \HH\Lib\Str\split($previous, ','),
                $s->get<Hacklar\Clock>(),
            );
            $urls->useAssetOrigin(setting('ASSET_URL', ''));
            return $urls;
        });
        $services->singleton<\Illuminate\Encryption\Encrypter>($_ ==> \Hacklar\EncryptionConfig::configured());
        $services->bind<\Illuminate\Contracts\Encryption\Encrypter>(
            $s ==> $s->get<\Illuminate\Encryption\Encrypter>(),
        );
        $services->singleton<\Illuminate\Filesystem\FilesystemManager>($_ ==> storageDisks());
        $services->singleton<\Illuminate\Contracts\Filesystem\Filesystem>($s ==> storageDisk($s->get<\Illuminate\Filesystem\FilesystemManager>()));
        $services->singleton<\Illuminate\Mail\MailManager>($s ==> mailManager($s));
        $services->singleton<\Illuminate\Contracts\Mail\Factory>(
            $s ==> $s->get<\Illuminate\Mail\MailManager>(),
        );
        $services->singleton<\Illuminate\Notifications\ChannelManager>(
            $s ==> notifications($s),
        );
        $services->bind<\Illuminate\Contracts\Notifications\Dispatcher>(
            $s ==> $s->get<\Illuminate\Notifications\ChannelManager>(),
        );
        $services->bind<\Illuminate\Contracts\Notifications\Factory>(
            $s ==> $s->get<\Illuminate\Notifications\ChannelManager>(),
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
        $services->singleton<\Illuminate\Queue\QueueManager>(
            $s ==> $s->get<\Hacklar\QueueConnections>()
                ->manager()
                ->usePauseState(
                    new Hacklar\QueuePauseState($db, $s->get<Hacklar\Clock>()),
                    $s->get<Hacklar\QueuePauseEvents>()->dispatcher,
                )
                ->useWorkerEvents($s->get<Hacklar\WorkerEvents>()->dispatcher),
        );
        $services->singleton<\Laravel\Workflow\WorkflowEvents>(
            $_ ==> workflowEvents($packages, $logger),
        );
        $openJobs = (
            \Illuminate\Container\Container $s,
            ?string $connection,
            ?string $lane,
        ) ==> jobs(
            $db,
            $lane,
            $connection,
            false,
            $s->get<\Hacklar\QueueConnections>(),
            $s->get<\Laravel\Workflow\WorkflowEvents>(),
            () ==> $s->get<\Illuminate\Contracts\Mail\Factory>(),
            $workflow,
            $s->get<\Illuminate\Notifications\ChannelManager>(),
        )->withDeliveryEvents($s->get<Hacklar\WorkerEvents>()->dispatcher);
        $services->singleton<Hacklar\JobQueue>(
            $s ==> $openJobs($s, null, null),
        );
        $resolveJobs = (
            \Illuminate\Container\Container $s,
            ?string $connection,
            ?string $lane,
        ) ==> $connection is null && $lane is null
            ? $s->get<Hacklar\JobQueue>()
            : $openJobs($s, $connection, $lane);
        $services->singleton<\Illuminate\Bus\Dispatcher>(
            $s ==> new \Illuminate\Bus\Dispatcher(
                ($connection, $lane) ==> $resolveJobs($s, $connection, $lane),
                $s->get<\Illuminate\Queue\QueueManager>()->queueRoutes(),
                $s,
            ),
        );
        bindBatches(
            $services,
            $db,
            ($connection, $lane) ==> $resolveJobs($services, $connection, $lane),
        );
        $services->bind<\Illuminate\Contracts\Bus\Dispatcher>(
            $s ==> $s->get<\Illuminate\Bus\Dispatcher>(),
        );
        $services->bind<\Illuminate\Contracts\Bus\QueueingDispatcher>(
            $s ==> $s->get<\Illuminate\Bus\Dispatcher>(),
        );
        $services->singleton<\Illuminate\Broadcasting\BroadcastManager>(
            $s ==> broadcastManager($s, $db),
        );
        $services->bind<\Illuminate\Contracts\Broadcasting\Factory>(
            $s ==> $s->get<\Illuminate\Broadcasting\BroadcastManager>(),
        );
        $services->singleton<Hacklar\BrowserForm>(
            $_ ==> new Hacklar\BrowserForm($db, '/app', keyset['id', 'name', 'email']),
        );
        $services->singleton<\Illuminate\Redis\RedisManager>($_ ==> redisConnections());
        $services->singleton<\Illuminate\Cache\CacheManager>(
            $s ==> cacheManager($db, $s->get<\Illuminate\Redis\RedisManager>()),
        );
        $services->singleton<\Illuminate\Cache\Repository>(
            $s ==> $s->get<\Illuminate\Cache\CacheManager>()->store(),
        );
        $services->singleton<Hacklar\BrowserAuth>(
            $s ==> new Hacklar\BrowserAuth($s->get<\Illuminate\Database\Connection>()),
        );
        accountServices($services);
        $services->singleton<\Illuminate\Auth\SessionGuard<BrowserUser>>($s ==> {
            $accounts = $s->get<AccountProvider>();
            return new \Illuminate\Auth\SessionGuard<BrowserUser>(
                $s->get<Hacklar\BrowserAuth>(),
                $identity ==> BrowserUser::find($accounts, $identity),
            );
        });
        $services->singleton<\Illuminate\Database\DatabaseManager>($_ ==> $connections);
        $services->singleton<Models\UsersRecords>(
            $s ==> searchableUsers(
                $db,
                $connections->connection('default'),
                () ==> $s->get<Hacklar\JobQueue>(),
            ),
        );
        $services->singleton<\Illuminate\Database\Connection>($_ ==> $db);
    })
        ->withRouting(null, shape('web' => \App\Routes\web<>))
        ->withRouting(($routes, $services) ==> {
            runtimeRoutes($routes, $services);
            $db = $services->get<\Illuminate\Database\Connection>();
            $models = $connections->connection('default');
            $routes->get('/users', async $r ==> {
                $rows = await Models\Users::query(
                    \Laravel\Tracing\TracedExecutor::wrap($models, $r->span),
                )->orderBy(#id)
                    ->limit(100)
                    ->getSummary();
                return \Illuminate\Http\Response::json($rows);
            });
            $routes->getModel(
                '/users/{id}',
                $id ==> Models\Users::find($id, $models),
                async ($request, $user) ==> (new UserResource($user))->toResponse($request),
            );
            $form = $services->get<Hacklar\BrowserForm>();
            $sessions = $services->get<\Illuminate\Session\Middleware\StartSession>();
            $routes->group(
                shape(
                    'middleware' => vec[
                        (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==>
                            $sessions->handle($r, $next),
                        (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==> $form->submit($r, $next),
                    ],
                ),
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
                                \Laravel\Inertia\Inertia::flash($request, 'notice', 'Person added.');
                            return \Illuminate\Http\Response::json($row, 201);
                        },
                    );
                },
            );
        });
    $app = $builder->create();
    $sessions = $app->get<\Illuminate\Session\Middleware\StartSession>();
    $sessionConfig =
        $app->get<\Illuminate\Session\SessionManager>()->getSessionConfig();
    $sessionCookie =
        $sessionConfig['cookie'] ?? \Illuminate\Session\Store::COOKIE;
    $builder->withMiddleware(async ($request, $next) ==> {
        if (
            \HH\Lib\Str\starts_with($request->path, '/account/') &&
            (
                $request->method === 'GET' ||
                $request->getContentTypeFormat() === 'form'
            )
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
