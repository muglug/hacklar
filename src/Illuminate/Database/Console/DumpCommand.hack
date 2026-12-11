namespace Illuminate\Database\Console;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Database\Events\{MigrationsPruned, SchemaDumped};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Filesystem\Filesystem;
use type HackCompat\Database\DatabaseConsoleEvent;

/**
 * Laravel's schema:dump. The schema state dumps in-process (see
 * Schema\SchemaState). The default path is <schema directory>/<connection>-
 * schema.sql, with the directory given to the constructor: Laravel's
 * database/schema holds this project's model snapshots. --prune deletes
 * the migration directory given to the constructor, as Laravel deletes
 * database/migrations; refresh the manifest afterwards.
 */
final class DumpCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\Prohibitable;

    public function __construct(
        protected DatabaseManager $connections,
        protected string $schemaDirectory,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?string $migrationDirectory = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?Dispatcher<DatabaseConsoleEvent> $dispatcher = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected string $migrationTable = 'lara_migrations',
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'schema:dump [--database=NAME] [--path=PATH] [--prune] [--without-migration-data]',
            0,
            0,
            dict[
                'database' => \Hacklar\OptionType::VALUE,
                'path' => \Hacklar\OptionType::VALUE,
                'prune' => \Hacklar\OptionType::FLAG,
                'without-migration-data' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        if (await $this->isProhibited())
            throw new \Hacklar\CommandFailed('', 1);
        $connection =
            $this->connections->connection($this->option('database'))->writer();
        $path = $this->path($connection);
        $this->buffered = vec[];
        await $this->schemaState($connection)->dump($connection, $path);
        foreach ($this->buffered as $buffer)
            await $this->getOutput()->write($buffer);
        await $this->dispatcher
            ?->dispatch(new SchemaDumped($connection, $path));
        $info = 'Database schema dumped';
        $migrations = $this->migrationDirectory;
        if ($this->hasOption('prune')) {
            invariant(
                $migrations is nonnull,
                'No migration directory to prune',
            );
            (new Filesystem())->deleteDirectory($migrations, false);
            $info .= ' and pruned';
            await $this->dispatcher
                ?->dispatch(new MigrationsPruned($connection, $migrations));
        }
        await \HackCompat\Console\Components::info(
            $this->getOutput(),
            $info.' successfully.',
        );
    }

    // The schema state's output, collected because console output is
    // written asynchronously.
    private vec<string> $buffered = vec[];

    protected function schemaState(
        Connection $connection,
    ): \Illuminate\Database\Schema\SchemaState {
        return $connection->getSchemaState()
            ->withMigrationTable(
                $this->hasOption('without-migration-data')
                    ? null
                    : $this->migrationTable,
            )
            ->handleOutputUsing($buffer ==> {
                $this->buffered[] = $buffer;
            });
    }

    protected function path(Connection $connection): string {
        $path = $this->option('path') ??
            $this->schemaDirectory.'/'.$connection->getName().'-schema.sql';
        (new Filesystem())->ensureDirectoryExists(\dirname($path));
        return $path;
    }
}
