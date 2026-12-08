namespace Illuminate\Queue\Console;

/**
 * Laravel's make:queue-failed-table command (queue:failed-table): writes a
 * migration for the failed queue jobs database table, which the database
 * failed-job providers read. Laravel also treats the skeleton's 0001_01_01
 * migrations as existing; this project has no skeleton migrations.
 */
final class FailedTableCommand
    extends \Illuminate\Console\MigrationGeneratorCommand {
    // Laravel reads the table name from config (queue.failed.table).
    public function __construct(
        \Illuminate\Filesystem\Filesystem $files,
        \Illuminate\Database\Migrations\MigrationCreator $creator,
        string $migrationPath,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: the configured table. */
        private string $table = 'failed_jobs',
    ) {
        parent::__construct($files, $creator, $migrationPath);
    }

    <<__Override>>
    protected function names(): vec<string> {
        return vec['make:queue-failed-table', 'queue:failed-table'];
    }

    // Get the migration table name.
    <<__Override>>
    protected function migrationTableName(): string {
        return $this->table;
    }

    // Get the path to the migration stub file.
    <<__Override>>
    protected function migrationStubFile(): string {
        return __DIR__.'/stubs/failed_jobs.stub';
    }
}
