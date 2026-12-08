namespace Illuminate\Console;

use namespace HH\Lib\{C, Regex, Str};
use type Illuminate\Database\Migrations\MigrationCreator;
use type Illuminate\Filesystem\Filesystem;

/**
 * Laravel's base for the make:*-table commands, which write a migration
 * for a framework table. The migration is a manifest migration (see
 * MigrationCreator): the creator writes a create_<table>_table file into
 * the constructor's directory and the command replaces its body with the
 * stub, whose {{table}} and {{ id }} placeholders become the table and the
 * migration ID. Laravel resolves the creator and the database path from
 * the container; here they are constructor arguments. Each command
 * registers its signature and aliases on the console itself.
 */
abstract class MigrationGeneratorCommand extends Command {
    // Create a new migration generator command instance.
    public function __construct(
        protected Filesystem $files,
        protected MigrationCreator $creator,
        protected string $migrationPath,
    ) {}

    // The command name and its aliases.
    abstract protected function names(): vec<string>;

    // Get the migration table name.
    abstract protected function migrationTableName(): string;

    // Get the path to the migration stub file.
    abstract protected function migrationStubFile(): string;

    public function register(Application $artisan): void {
        $this->setApplication($artisan);
        foreach ($this->names() as $name) {
            $artisan->options($name, 0, 0, dict[], async $input ==> {
                $this->setInput($input);
                await $this->handle();
            });
        }
    }

    // Execute the console command.
    public async function handle(): Awaitable<void> {
        $table = $this->migrationTableName();

        if ($this->migrationExists($table)) {
            throw new \Hacklar\CommandFailed('Migration already exists.', 1);
        }

        $this->replaceMigrationPlaceholders(
            $this->createBaseMigration($table),
            $table,
        );

        await $this->components->info('Migration created successfully.');
    }

    // Create a base migration file for the table.
    protected function createBaseMigration(string $table): string {
        return $this->creator
            ->create('create_'.$table.'_table', $this->migrationPath);
    }

    // Replace the placeholders in the generated migration file.
    protected function replaceMigrationPlaceholders(
        string $path,
        string $table,
    ): void {
        // The creator's namespace, from the file it wrote.
        $match = Regex\first_match(
            $this->files->get($path),
            re"/^namespace ([^;]+);/m",
        );
        $namespace = $match is null ? 'App\\Migrations' : $match[1];
        $stub = Str\replace_every(
            $this->files->get($this->migrationStubFile()),
            dict[
                '{{table}}' => $table,
                '{{ id }}' => \basename($path, '.hack'),
                '{{ namespace }}' => $namespace,
            ],
        );

        $this->files->put($path, $stub);
    }

    // Determine whether a migration for the table already exists.
    protected function migrationExists(string $table): bool {
        return !C\is_empty(
            $this->files
                ->glob(
                    $this->migrationPath.'/*_create_'.$table.'_table.hack',
                ) ??
                vec[],
        );
    }
}
