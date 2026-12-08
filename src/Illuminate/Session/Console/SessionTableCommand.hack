namespace Illuminate\Session\Console;

/**
 * Laravel's make:session-table command (session:table): writes a migration
 * for the sessions table, which DatabaseSessionHandler reads. Laravel also
 * treats the skeleton's 0001_01_01 migrations as existing; this project
 * has no skeleton migrations.
 */
final class SessionTableCommand
    extends \Illuminate\Console\MigrationGeneratorCommand {

    <<__Override>>
    protected function names(): vec<string> {
        return vec['make:session-table', 'session:table'];
    }

    // Get the migration table name.
    <<__Override>>
    protected function migrationTableName(): string {
        return 'sessions';
    }

    // Get the path to the migration stub file.
    <<__Override>>
    protected function migrationStubFile(): string {
        return __DIR__.'/stubs/database.stub';
    }
}
