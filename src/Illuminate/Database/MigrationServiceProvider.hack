namespace Illuminate\Database;

use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's MigrationServiceProvider: the migration repository (on the
 * default connection's write side, in the "database.migrations.table"
 * table), the creator and the migrator. Laravel also registers the
 * migrate commands here; their commands take this project's migration
 * manifest, so the application registers them where it has the manifest.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class MigrationServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Migrations\MigrationRepositoryInterface>(
                $container ==> new Migrations\DatabaseMigrationRepository(
                    $container->get<DatabaseManager>()->connection()->writer(),
                    self::table($container),
                ),
            );
            $services->singleton<Migrations\MigrationCreator>(
                $_ ==> new Migrations\MigrationCreator(
                    new \Illuminate\Filesystem\Filesystem(),
                ),
            );
            $services->singleton<Migrations\Migrator>(
                $container ==> new Migrations\Migrator(
                    $container->get<Migrations\MigrationRepositoryInterface>(),
                    $container->get<DatabaseManager>()->connection()->writer(),
                ),
            );
        });
    }

    private static function table(
        \Illuminate\Container\Container $container,
    ): string {
        if (!$container->bound<\Illuminate\Config\Repository>())
            return 'lara_migrations';
        $config = $container->get<\Illuminate\Config\Repository>()
            ->get('database.migrations');
        if ($config is string) return $config;
        $table =
            $config is KeyedContainer<_, _> ? ($config['table'] ?? null) : null;
        return $table is string ? $table : 'lara_migrations';
    }

    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            Migrations\MigrationRepositoryInterface::class,
            Migrations\MigrationCreator::class,
            Migrations\Migrator::class,
        ];
    }
}
