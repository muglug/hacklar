namespace Illuminate\Database;

use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's DatabaseServiceProvider. It binds the ConnectionFactory, the
 * DatabaseManager (empty unless the application bound its own; connections
 * are added to it or opened from the configuration), the DatabaseTransactionsManager and the concurrency
 * and lost-connection detectors. Laravel's db.connection and db.schema
 * aliases, and the Eloquent resolver and dispatcher wiring in boot(), are
 * left out: connections are added explicitly and models are given their
 * connection by their generated queries.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class DatabaseServiceProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Connectors\ConnectionFactory>(
                $container ==> new Connectors\ConnectionFactory($container),
            );
            if (!$this->app->bound<DatabaseManager>())
                $services->singleton<DatabaseManager>(
                    $container ==> new DatabaseManager(
                        $container,
                        $container->get<Connectors\ConnectionFactory>(),
                    ),
                );
            $services->singleton<DatabaseTransactionsManager>(
                $_ ==> new DatabaseTransactionsManager(),
            );
            $services->singleton<
                \Illuminate\Contracts\Database\ConcurrencyErrorDetector,
            >($_ ==> new ConcurrencyErrorDetector());
            $services->singleton<
                \Illuminate\Contracts\Database\LostConnectionDetector,
            >($_ ==> new LostConnectionDetector());
        });
    }
}
