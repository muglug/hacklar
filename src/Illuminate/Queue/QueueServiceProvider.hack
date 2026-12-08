namespace Illuminate\Queue;

use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Queue\QueueServiceProvider. Laravel's "queue"
 * binding is the QueueManager class (and the queue Factory and Monitor
 * contracts), "queue.listener" is the Listener, "queue.routes" the
 * manager's QueueRoutes and "queue.failer" the FailedJobProviderInterface
 * chosen by queue.failed.driver (database-uuids, database by table, file
 * or null). The manager starts with the database, sync and discard
 * connections and reads queue.default and the default queue name from
 * config. Laravel registers a connector per driver and opens connections
 * from queue.connections when asked; the Hack manager keeps named
 * connections, so registerConnectors() adds each configured connection
 * (other than the built-in names) with its driver's connector: null,
 * sync, database, redis (over the RedisManager's queue.connections.*.
 * connection), sqs (over a SigV4-signed curl client, from the key and
 * secret when given, else the AWS credential chain; the endpoint
 * defaults to the region's) and failover. A configured connection must
 * not also be added by hand. The worker is not bound:
 * Hacklar\JobQueue and WorkCommand's runner build it. Laravel's
 * serializable-closure hooks are not needed, as closures are registered by
 * name (CallQueuedClosure), and the beanstalkd, background and deferred
 * connectors and the DynamoDB failed-job store are not ported.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class QueueServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    use SerializesAndRestoresModelIdentifiers;

    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerManager();
        $this->registerListener();
        $this->registerRoutes();
        $this->registerFailedJobServices();
    }

    // Register the queue manager.
    protected function registerManager(): void {
        $this->app->withServices($services ==> {
            $services->singleton<QueueManager>($container ==> {
                $manager = new QueueManager(
                    self::string($container, 'queue.default') ?? 'database',
                    self::string(
                        $container,
                        'queue.connections.database.queue',
                    ) ??
                        'default',
                );
                $this->registerConnectors($manager, $container);
                return $manager;
            });
            $services->bind<\Illuminate\Contracts\Queue\Factory>(
                $container ==> $container->get<QueueManager>(),
            );
            $services->bind<\Illuminate\Contracts\Queue\Monitor>(
                $container ==> $container->get<QueueManager>(),
            );
        });
    }

    // Register the connectors for the configured queue connections.
    public function registerConnectors(
        QueueManager $manager,
        Container $container,
    ): void {
        $this->registerNullConnector($manager, $container);
        $this->registerSyncConnector($manager, $container);
        $this->registerDatabaseConnector($manager, $container);
        $this->registerRedisConnector($manager, $container);
        $this->registerSqsConnector($manager, $container);
        $this->registerFailoverConnector($manager, $container);
    }

    // Register the Null queue connector.
    protected function registerNullConnector(
        QueueManager $manager,
        Container $container,
    ): void {
        foreach (self::configured($container, 'null') as $name => $config)
            $manager->addConnector(
                $name,
                new Connectors\NullConnector(),
                self::field($config, 'queue'),
            );
    }

    // Register the Sync queue connector.
    protected function registerSyncConnector(
        QueueManager $manager,
        Container $container,
    ): void {
        foreach (self::configured($container, 'sync') as $name => $config)
            $manager->addConnector(
                $name,
                new Connectors\SyncConnector(),
                self::field($config, 'queue'),
            );
    }

    // Register the database queue connector.
    protected function registerDatabaseConnector(
        QueueManager $manager,
        Container $container,
    ): void {
        foreach (self::configured($container, 'database') as $name => $config)
            $manager->addConnector(
                $name,
                new Connectors\DatabaseConnector(),
                self::field($config, 'queue'),
            );
    }

    // Register the Redis queue connector.
    protected function registerRedisConnector(
        QueueManager $manager,
        Container $container,
    ): void {
        $connections = self::configured($container, 'redis');
        if (
            \HH\Lib\C\is_empty($connections) ||
            !$container->bound<\Illuminate\Redis\RedisManager>()
        ) return;
        $redis = $container->get<\Illuminate\Redis\RedisManager>();
        foreach ($connections as $name => $config) {
            $connection = self::field($config, 'connection');
            $manager->addConnector(
                $name,
                new Connectors\RedisConnector(
                    $redis->connection($connection),
                    $connection ?? 'default',
                ),
                self::field($config, 'queue'),
            );
        }
    }

    // Register the Amazon SQS queue connector. Laravel's connector builds
    // an SqsClient from the connection's config; the Hack connector takes
    // a SigV4-signed client for the endpoint.
    protected function registerSqsConnector(
        QueueManager $manager,
        Container $container,
    ): void {
        foreach (self::configured($container, 'sqs') as $name => $config) {
            $region = self::field($config, 'region') ?? 'us-east-1';
            $endpoint = \HH\Lib\Str\strip_suffix(
                self::field($config, 'endpoint') ??
                    'https://sqs.'.$region.'.amazonaws.com',
                '/',
            );
            $signing = shape(
                'origin' => $endpoint,
                'region' => $region,
                'service' => 'sqs',
            );
            $key = self::field($config, 'key') ?? '';
            if ($key !== '') {
                $signing['access_key'] = $key;
                $signing['secret'] = self::field($config, 'secret') ?? '';
                $token = self::field($config, 'token') ?? '';
                if ($token !== '') $signing['token'] = $token;
            } else {
                $signing['credentials'] =
                    \Hacklar\AwsCredentialChain::configured();
            }
            $manager->addConnector(
                $name,
                new Connectors\SqsConnector(
                    new \Hacklar\CurlClient($signing, 60),
                    $endpoint,
                    self::field($config, 'prefix') ?? '',
                    30,
                    '',
                    null,
                    self::field($config, 'suffix') ?? '',
                ),
                self::field($config, 'queue'),
            );
        }
    }

    // Register the failover queue connector.
    protected function registerFailoverConnector(
        QueueManager $manager,
        Container $container,
    ): void {
        foreach (self::configured($container, 'failover') as $name => $config) {
            $names = $config['connections'] ?? null;
            $manager->addConnector(
                $name,
                new Connectors\FailoverConnector(
                    $manager,
                    $names is vec<_>
                        ? \HH\Lib\Vec\filter_nulls(\HH\Lib\Vec\map(
                            $names,
                            $one ==> $one is string ? $one : null,
                        ))
                        : vec[],
                ),
                self::field($config, 'queue'),
            );
        }
    }

    // The configured queue connections with the driver, except the
    // manager's built-in database, sync and discard connections.
    private static function configured(
        Container $container,
        string $driver,
    ): dict<string, dict<arraykey, mixed>> {
        if (!$container->bound<Config>()) return dict[];
        $connections = $container->get<Config>()->get('queue.connections');
        if (!($connections is KeyedContainer<_, _>)) return dict[];
        $configured = dict[];
        foreach ($connections as $name => $config) {
            if (
                !($name is string) ||
                \HH\Lib\C\contains_key(
                    keyset['database', 'sync', 'discard'],
                    $name,
                ) ||
                !($config is KeyedContainer<_, _>)
            ) continue;
            $config = dict($config);
            if (($config['driver'] ?? null) === $driver)
                $configured[$name] = $config;
        }
        return $configured;
    }

    private static function field(
        dict<arraykey, mixed> $config,
        string $key,
    ): ?string {
        $value = $config[$key] ?? null;
        return $value is string ? $value : null;
    }

    // Register the queue listener.
    protected function registerListener(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Listener>(
                $_container ==> new Listener($this->app->basePath()),
            );
        });
    }

    // Register the default queue routes binding.
    protected function registerRoutes(): void {
        $this->app->withServices($services ==> {
            $services->singleton<QueueRoutes>(
                $container ==> $container->get<QueueManager>()->queueRoutes(),
            );
        });
    }

    // Register the failed job services.
    protected function registerFailedJobServices(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Failed\FailedJobProviderInterface>(
                $container ==> $this->failedJobProvider($container),
            );
        });
    }

    // The failed job provider queue.failed configures.
    protected function failedJobProvider(
        Container $container,
    ): Failed\FailedJobProviderInterface {
        $driver = self::string($container, 'queue.failed.driver');
        if ($driver === 'null')
            return new Failed\NullFailedJobProvider();
        if ($driver === 'file')
            return new Failed\FileFailedJobProvider(
                self::string($container, 'queue.failed.path') ??
                    $this->app->storagePath('framework/cache/failed-jobs.json'),
                self::integer($container, 'queue.failed.limit') ?? 100,
                $container->bound<\Illuminate\Cache\CacheManager>()
                    ? () ==> $container->get<\Illuminate\Cache\CacheManager>()
                        ->store('file')
                        ->getStore() as \Illuminate\Contracts\Cache\LockProvider
                    : null,
            );
        if ($driver === 'database-uuids')
            return $this->databaseUuidFailedJobProvider($container);
        if (self::string($container, 'queue.failed.table') is nonnull)
            return $this->databaseFailedJobProvider($container);
        return new Failed\NullFailedJobProvider();
    }

    // Create a new database failed job provider.
    protected function databaseFailedJobProvider(
        Container $container,
    ): Failed\DatabaseFailedJobProvider {
        return new Failed\DatabaseFailedJobProvider(
            $container->get<\Illuminate\Database\DatabaseManager>(),
            self::string($container, 'queue.failed.database'),
            self::string($container, 'queue.failed.table') ?? 'failed_jobs',
        );
    }

    // Create a new database failed job provider that uses UUIDs as IDs.
    protected function databaseUuidFailedJobProvider(
        Container $container,
    ): Failed\DatabaseUuidFailedJobProvider {
        return new Failed\DatabaseUuidFailedJobProvider(
            $container->get<\Illuminate\Database\DatabaseManager>(),
            self::string($container, 'queue.failed.database'),
            self::string($container, 'queue.failed.table') ?? 'failed_jobs',
        );
    }

    private static function string(Container $container, string $key): ?string {
        if (!$container->bound<Config>()) return null;
        $value = $container->get<Config>()->get($key);
        return $value is string ? $value : null;
    }

    private static function integer(Container $container, string $key): ?int {
        if (!$container->bound<Config>()) return null;
        $value = $container->get<Config>()->get($key);
        return $value is int ? $value : null;
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            QueueManager::class,
            \Illuminate\Contracts\Queue\Factory::class,
            \Illuminate\Contracts\Queue\Monitor::class,
            Listener::class,
            QueueRoutes::class,
            Failed\FailedJobProviderInterface::class,
        ];
    }
}
