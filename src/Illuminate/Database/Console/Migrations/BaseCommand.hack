namespace Illuminate\Database\Console\Migrations;

use type Illuminate\Database\Migrations\Migrator;

/**
 * Laravel's base for the migrate commands. Laravel collects migration
 * paths from --path, the migrator and database/migrations; migrations here
 * are the generated manifest's records, given to the constructor, so
 * getMigrationPaths() returns those records and --path and --realpath are
 * not offered. The migrator holds its connection, so --database is not
 * offered either: register commands over another migrator for another
 * connection.
 */
abstract class BaseCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected Migrator $migrator,
        protected vec<\HackCompat\Migration> $migrations = vec[],
    ) {}

    protected function getMigrationPaths(): vec<\HackCompat\Migration> {
        return $this->migrations;
    }
}
