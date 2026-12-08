namespace Illuminate\Session\Console;

use namespace HH\Lib\C;

/**
 * Laravel's make:session-table (alias session:table): a migration for the
 * database session handler's table, built with a Blueprint as this
 * project's migrations are. Laravel also treats the skeleton's
 * 0001_01_01_000000_create_users_table migration, which creates the
 * sessions table, as existing; the skeleton's migration here has the same
 * name with a .hack extension.
 */
final class SessionTableCommand
    extends \Illuminate\Console\MigrationGeneratorCommand {
    protected string $description =
        'Create a migration for the session database table';

    <<__Override>>
    public function getName(): string {
        return 'make:session-table';
    }

    <<__Override>>
    protected function commandAliases(): vec<string> {
        return vec['session:table'];
    }

    // Get the migration table name.
    protected function migrationTableName(): string {
        return 'sessions';
    }

    // Get the path to the migration stub file.
    protected function migrationStubFile(): string {
        return __DIR__.'/stubs/database.stub';
    }

    // Determine whether a migration for the table already exists.
    <<__Override>>
    protected function migrationExists(string $table): bool {
        $migrations = $this->laravel->databasePath('migrations');
        return C\any(
            vec[
                $migrations.'/*_create_'.$table.'_table.hack',
                $migrations.'/0001_01_01_000000_create_users_table.hack',
            ],
            $path ==> !C\is_empty($this->files->glob($path) ?? vec[]),
        );
    }
}
