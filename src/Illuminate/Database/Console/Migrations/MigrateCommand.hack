namespace Illuminate\Database\Console\Migrations;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Events\SchemaLoaded;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Events\Dispatcher;
use type HackCompat\Console\Components;
use type HackCompat\Database\DatabaseConsoleEvent;

/**
 * Laravel's migrate command over the manifest's migrations (see
 * BaseCommand). The schema dump to load into an empty database is
 * --schema-path or the constructor's path: Laravel's default under
 * database/schema would sit among this project's model snapshots.
 * Laravel's creation of a missing database and --isolated are not ported.
 */
final class MigrateCommand extends BaseCommand {
    use \Illuminate\Console\ConfirmableTrait;

    public function __construct(
        Migrator $migrator,
        vec<\HackCompat\Migration> $migrations = vec[],
        protected ?Dispatcher<DatabaseConsoleEvent> $dispatcher = null,
        protected ?string $schemaPath = null,
    ) {
        parent::__construct($migrator, $migrations);
    }

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'migrate [--force] [--schema-path=PATH] [--schema-only] [--pretend] [--seed] [--seeder=NAME] [--step] [--graceful]',
            0,
            0,
            dict[
                'force' => \Hacklar\OptionType::FLAG,
                'schema-path' => \Hacklar\OptionType::VALUE,
                'schema-only' => \Hacklar\OptionType::FLAG,
                'pretend' => \Hacklar\OptionType::FLAG,
                'seed' => \Hacklar\OptionType::FLAG,
                'seeder' => \Hacklar\OptionType::VALUE,
                'step' => \Hacklar\OptionType::FLAG,
                'graceful' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $confirmed = await $this->confirmToProceed();
        if (!$confirmed) throw new \Hacklar\CommandFailed('', 1);
        try {
            await $this->runMigrations();
        } catch (\Throwable $e) {
            if ($this->hasOption('graceful')) {
                await Components::warn($this->getOutput(), $e->getMessage());
                return;
            }
            throw $e;
        }
    }

    protected async function runMigrations(): Awaitable<void> {
        await $this->prepareDatabase();
        if (!$this->hasOption('schema-only'))
            await $this->migrator
                ->setOutput($this->getOutput())
                ->runPending(
                    $this->getMigrationPaths(),
                    shape(
                        'pretend' => $this->hasOption('pretend'),
                        'step' => $this->hasOption('step') ? 1 : 0,
                    ),
                );
        if ($this->hasOption('seed') && !$this->hasOption('pretend'))
            await $this->call(
                'db:seed',
                vec[
                    '--class='.($this->option('seeder') ?? 'DatabaseSeeder'),
                    '--force',
                ],
            );
    }

    protected async function prepareDatabase(): Awaitable<void> {
        if (!await $this->migrator->repositoryExists()) {
            await Components::info($this->getOutput(), 'Preparing database.');
            await Components::task(
                $this->getOutput(),
                'Creating migration table',
                async () ==> {
                    await $this->migrator->getRepository()->createRepository();
                    return true;
                },
                $_ ==> 'DONE',
            );
            await $this->newLine();
        }
        if (
            !await $this->migrator->hasRunAnyMigrations() &&
            !$this->hasOption('pretend')
        )
            await $this->loadSchemaState();
    }

    protected async function loadSchemaState(): Awaitable<void> {
        $connection = $this->migrator->resolveConnection();
        $path = $this->schemaPath($connection);
        if ($path is null || !\is_file($path)) return;
        await Components::info(
            $this->getOutput(),
            'Loading stored database schemas.',
        );
        await Components::task(
            $this->getOutput(),
            $path,
            async () ==> {
                // The dump recreates the ledger with its rows.
                await $this->migrator->deleteRepository();
                await $connection->getSchemaState()->load($path);
                return true;
            },
            $_ ==> 'DONE',
        );
        await $this->newLine();
        await $this->dispatcher
            ?->dispatch(new SchemaLoaded($connection, $path));
    }

    protected function schemaPath(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        \Illuminate\Database\Connection $connection,
    ): ?string {
        return $this->option('schema-path') ?? $this->schemaPath;
    }
}
