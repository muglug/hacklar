namespace Illuminate\Cache\Console;

/**
 * Laravel's make:cache-table command (cache:table): writes a migration for
 * the cache and cache_locks tables, which DatabaseStore and DatabaseLock
 * read. Laravel also treats the skeleton's 0001_01_01 migrations as
 * existing; this project has no skeleton migrations.
 */
final class CacheTableCommand
    extends \Illuminate\Console\MigrationGeneratorCommand {

    <<__Override>>
    protected function names(): vec<string> {
        return vec['make:cache-table', 'cache:table'];
    }

    // Get the migration table name.
    <<__Override>>
    protected function migrationTableName(): string {
        return 'cache';
    }

    // Get the path to the migration stub file.
    <<__Override>>
    protected function migrationStubFile(): string {
        return __DIR__.'/stubs/cache.stub';
    }
}
