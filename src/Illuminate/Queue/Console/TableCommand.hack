namespace Illuminate\Queue\Console;

/**
 * Laravel's make:queue-table command (queue:table): writes a migration for
 * the queue jobs database table. The database queue here is
 * Hacklar\JobQueue over its own lara_jobs table, so this writes Laravel's
 * jobs table for applications that read it. Laravel also treats the
 * skeleton's 0001_01_01 migrations as existing; this project has no
 * skeleton migrations.
 */
final class TableCommand extends \Illuminate\Console\MigrationGeneratorCommand {
    // Laravel reads the table name from config
    // (queue.connections.database.table).
    public function __construct(
        \Illuminate\Filesystem\Filesystem $files,
        \Illuminate\Database\Migrations\MigrationCreator $creator,
        string $migrationPath,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: the configured table. */
        private string $table = 'jobs',
    ) {
        parent::__construct($files, $creator, $migrationPath);
    }

    <<__Override>>
    protected function names(): vec<string> {
        return vec['make:queue-table', 'queue:table'];
    }

    // Get the migration table name.
    <<__Override>>
    protected function migrationTableName(): string {
        return $this->table;
    }

    // Get the path to the migration stub file.
    <<__Override>>
    protected function migrationStubFile(): string {
        return __DIR__.'/stubs/jobs.stub';
    }
}
