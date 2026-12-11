namespace Illuminate\Bus;

use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Bus\{
    Dispatcher as DispatcherContract,
    QueueingDispatcher as QueueingDispatcherContract,
};
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Bus\BusServiceProvider. The Dispatcher (and the bus
 * Dispatcher and QueueingDispatcher contracts) queues through the bound
 * Hacklar\JobQueue's resolver, where Laravel resolves the queue Factory's
 * connection, and routes jobs by the QueueManager's QueueRoutes when one
 * is bound. The BatchRepository is the DatabaseBatchRepository over the
 * queue.batching.database connection's writer and queue.batching.table;
 * the DynamoDB repository is not ported (see parity/class-omissions.tsv).
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class BusServiceProvider extends ServiceProvider implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Dispatcher>(
                $container ==> new Dispatcher(
                    self::queueResolver($container),
                    $container->bound<\Illuminate\Queue\QueueManager>()
                        ? $container->get<\Illuminate\Queue\QueueManager>()
                            ->queueRoutes()
                        : null,
                    $container,
                ),
            );
            $services->bind<DispatcherContract>(
                $container ==> $container->get<Dispatcher>(),
            );
            $services->bind<QueueingDispatcherContract>(
                $container ==> $container->get<Dispatcher>(),
            );
        });
        $this->registerBatchServices();
    }

    // Register the batch handling services.
    protected function registerBatchServices(): void {
        $this->app->withServices($services ==> {
            $services->singleton<BatchRepository>(
                $container ==> $container->get<DatabaseBatchRepository>(),
            );
            $services->singleton<DatabaseBatchRepository>(
                $container ==> new DatabaseBatchRepository(
                    new BatchFactory(self::queueResolver($container)),
                    $container->get<\Illuminate\Database\DatabaseManager>()
                        ->connection(
                            self::string($container, 'queue.batching.database'),
                        )
                        ->writer(),
                    self::string($container, 'queue.batching.table') ??
                        'job_batches',
                ),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            Dispatcher::class,
            DispatcherContract::class,
            QueueingDispatcherContract::class,
            BatchRepository::class,
            DatabaseBatchRepository::class,
        ];
    }

    // The job queue for a connection and queue name, resolved when a job
    // is queued, as Laravel resolves the queue connection then.
    private static function queueResolver(Container $container): QueueResolver {
        return ($connection, $queue) ==> $container->get<\Hacklar\JobQueue>()
            ->resolver()($connection, $queue);
    }

    private static function string(Container $container, string $key): ?string {
        if (!$container->bound<Config>()) return null;
        $value = $container->get<Config>()->get($key);
        return $value is string ? $value : null;
    }
}
