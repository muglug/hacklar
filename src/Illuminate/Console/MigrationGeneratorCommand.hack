namespace Illuminate\Console;

use namespace HH\Lib\{C, Str};
use type Illuminate\Database\Migrations\MigrationCreator;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application as Laravel;

/**
 * Laravel's base for the commands that write a migration for a framework
 * table (make:notifications-table, make:session-table). Hack differences:
 * - The migration is one of this project's manifest migrations (see
 *   MigrationCreator): a .hack file named <YmdHis>_create_<table>_table
 *   whose stub also fills in {{ id }} and {{ namespace }}.
 * - The creator is given to the constructor (a new MigrationCreator by
 *   default) where Laravel resolves 'migration.creator' from the
 *   container.
 * - The command name and aliases are methods the subclass declares;
 *   the failure status is raised as Hacklar\CommandFailed, as handlers
 *   return no status.
 */
abstract class MigrationGeneratorCommand extends Command {
    protected MigrationCreator $creator;

    public function __construct(
        protected Filesystem $files,
        protected Laravel $laravel,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?MigrationCreator $creator = null,
    ) {
        $this->creator = $creator ?? new MigrationCreator($files);
    }

    // Get the migration table name.
    abstract protected function migrationTableName(): string;

    // Get the path to the migration stub file.
    abstract protected function migrationStubFile(): string;

    // Hack-only: the command's aliases, as Laravel's $aliases property.
    protected function commandAliases(): vec<string> {
        return vec[];
    }

    public function register(Application $artisan): void {
        $this->setApplication($artisan);
        foreach (
            \HH\Lib\Vec\concat(
                vec[$this->getName()],
                $this->commandAliases(),
            ) as $name
        ) {
            $artisan->options($name, 0, 0, dict[], async $input ==> {
                $this->setInput($input);
                await $this->handle();
            });
            if ($this->description !== '')
                $artisan->describe($name, $this->description);
        }
    }

    // Execute the console command.
    public async function handle(): Awaitable<void> {
        $table = $this->migrationTableName();

        if ($this->migrationExists($table)) {
            await $this->components->error('Migration already exists.');

            throw new \Hacklar\CommandFailed('', 1);
        }

        $this->replaceMigrationPlaceholders(
            $this->createBaseMigration($table),
            $table,
        );

        await $this->components->info('Migration created successfully.');
    }

    // Create a base migration file for the table.
    protected function createBaseMigration(string $table): string {
        return $this->creator->create(
            'create_'.$table.'_table',
            $this->laravel->databasePath('migrations'),
        );
    }

    // Replace the placeholders in the generated migration file.
    protected function replaceMigrationPlaceholders(
        string $path,
        string $table,
    ): void {
        $stub = Str\replace_every(
            $this->files->get($this->migrationStubFile()),
            dict[
                '{{table}}' => $table,
                '{{ id }}' => \basename($path, '.hack'),
                '{{ namespace }}' => 'App\\Migrations',
            ],
        );

        $this->files->put($path, $stub);
    }

    // Determine whether a migration for the table already exists.
    protected function migrationExists(string $table): bool {
        return !C\is_empty(
            $this->files->glob(
                $this->laravel->databasePath('migrations').
                '/*_create_'.
                $table.
                '_table.hack',
            ) ??
                vec[],
        );
    }
}
