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
 * config; drivers whose transports need clients (Redis, SQS) are added
 * with QueueManager::add. The worker is not bound: Hacklar\JobQueue and
 * WorkCommand's runner build it. Laravel's serializable-closure hooks are
 * not needed, as closures are registered by name (CallQueuedClosure), and
 * the beanstalkd, background and deferred connectors and the DynamoDB
 * failed-job store are not ported.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class QueueServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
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
            $services->singleton<QueueManager>(
                $container ==> new QueueManager(
                    self::string($container, 'queue.default') ?? 'database',
                    self::string(
                        $container,
                        'queue.connections.database.queue',
                    ) ??
                        'default',
                ),
            );
            $services->bind<\Illuminate\Contracts\Queue\Factory>(
                $container ==> $container->get<QueueManager>(),
            );
            $services->bind<\Illuminate\Contracts\Queue\Monitor>(
                $container ==> $container->get<QueueManager>(),
            );
        });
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
        $table = self::string($container, 'queue.failed.table');
        if ($driver === 'database-uuids')
            return new Failed\DatabaseUuidFailedJobProvider(
                $container->get<\Illuminate\Database\DatabaseManager>(),
                self::string($container, 'queue.failed.database'),
                $table ?? 'failed_jobs',
            );
        if ($table is nonnull)
            return new Failed\DatabaseFailedJobProvider(
                $container->get<\Illuminate\Database\DatabaseManager>(),
                self::string($container, 'queue.failed.database'),
                $table,
            );
        return new Failed\NullFailedJobProvider();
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
