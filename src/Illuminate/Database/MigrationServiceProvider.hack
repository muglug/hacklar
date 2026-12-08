namespace Illuminate\Database;

use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;
use namespace Illuminate\Database\Console\Migrations as Commands;

/**
 * Laravel's MigrationServiceProvider: the migration repository (on the
 * default connection's write side, in the "database.migrations.table"
 * table), the creator, the migrator and the migrate commands. The commands
 * take the manifest records registered with Migrator::path() where
 * Laravel's find migration files on the migrator's paths; the application
 * registers each resolved command with the console, as Laravel's
 * commands() does. make:migration writes to database_path('migrations').
 * Laravel's string container keys (migrator, migration.repository,
 * migration.creator) are the classes here.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class MigrationServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    // Laravel's command names, each registered by its register*Command().
    protected dict<string, class<\Illuminate\Console\Command>> $commands = dict[
        'Migrate' => Commands\MigrateCommand::class,
        'MigrateFresh' => Commands\FreshCommand::class,
        'MigrateInstall' => Commands\InstallCommand::class,
        'MigrateRefresh' => Commands\RefreshCommand::class,
        'MigrateReset' => Commands\ResetCommand::class,
        'MigrateRollback' => Commands\RollbackCommand::class,
        'MigrateStatus' => Commands\StatusCommand::class,
        'MigrateMake' => Commands\MigrateMakeCommand::class,
    ];

    <<__Override>>
    public function register(): void {
        $this->registerRepository();
        $this->registerMigrator();
        $this->registerCreator();
        $this->registerCommands($this->commands);
    }

    protected function registerRepository(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Migrations\MigrationRepositoryInterface>(
                $container ==> new Migrations\DatabaseMigrationRepository(
                    $container->get<DatabaseManager>()->connection()->writer(),
                    self::table($container),
                ),
            );
        });
    }

    protected function registerMigrator(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Migrations\Migrator>(
                $container ==> new Migrations\Migrator(
                    $container->get<Migrations\MigrationRepositoryInterface>(),
                    $container->get<DatabaseManager>()->connection()->writer(),
                ),
            );
        });
    }

    protected function registerCreator(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Migrations\MigrationCreator>(
                $_ ==> new Migrations\MigrationCreator(
                    new \Illuminate\Filesystem\Filesystem(),
                ),
            );
        });
    }

    // Calls the register*Command() method of each named command.
    protected function registerCommands(
        dict<string, class<\Illuminate\Console\Command>> $commands,
    ): void {
        foreach ($commands as $command => $_) {
            switch ($command) {
                case 'Migrate':
                    $this->registerMigrateCommand();
                    break;
                case 'MigrateFresh':
                    $this->registerMigrateFreshCommand();
                    break;
                case 'MigrateInstall':
                    $this->registerMigrateInstallCommand();
                    break;
                case 'MigrateRefresh':
                    $this->registerMigrateRefreshCommand();
                    break;
                case 'MigrateReset':
                    $this->registerMigrateResetCommand();
                    break;
                case 'MigrateRollback':
                    $this->registerMigrateRollbackCommand();
                    break;
                case 'MigrateStatus':
                    $this->registerMigrateStatusCommand();
                    break;
                case 'MigrateMake':
                    $this->registerMigrateMakeCommand();
                    break;
                default:
                    throw new \InvalidArgumentException(
                        'Unknown migration command ['.$command.'].',
                    );
            }
        }
    }

    protected function registerMigrateCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\MigrateCommand>($container ==> {
                $migrator = $container->get<Migrations\Migrator>();
                return
                    new Commands\MigrateCommand($migrator, $migrator->paths());
            });
        });
    }

    protected function registerMigrateFreshCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\FreshCommand>(
                $container ==> new Commands\FreshCommand(
                    $container->get<Migrations\Migrator>(),
                ),
            );
        });
    }

    protected function registerMigrateInstallCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\InstallCommand>(
                $container ==> new Commands\InstallCommand(
                    $container->get<Migrations\MigrationRepositoryInterface>(),
                ),
            );
        });
    }

    protected function registerMigrateMakeCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\MigrateMakeCommand>(
                $container ==> new Commands\MigrateMakeCommand(
                    $container->get<Migrations\MigrationCreator>(),
                    $this->app->databasePath('migrations'),
                ),
            );
        });
    }

    protected function registerMigrateRefreshCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\RefreshCommand>(
                $_ ==> new Commands\RefreshCommand(),
            );
        });
    }

    protected function registerMigrateResetCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\ResetCommand>($container ==> {
                $migrator = $container->get<Migrations\Migrator>();
                return new Commands\ResetCommand($migrator, $migrator->paths());
            });
        });
    }

    protected function registerMigrateRollbackCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\RollbackCommand>($container ==> {
                $migrator = $container->get<Migrations\Migrator>();
                return
                    new Commands\RollbackCommand($migrator, $migrator->paths());
            });
        });
    }

    protected function registerMigrateStatusCommand(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Commands\StatusCommand>($container ==> {
                $migrator = $container->get<Migrations\Migrator>();
                return
                    new Commands\StatusCommand($migrator, $migrator->paths());
            });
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
        $provides = vec<class<nonnull>>[
            Migrations\MigrationRepositoryInterface::class,
            Migrations\MigrationCreator::class,
            Migrations\Migrator::class,
        ];
        foreach ($this->commands as $command)
            $provides[] = $command;
        return $provides;
    }
}
