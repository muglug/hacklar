namespace Illuminate\Foundation\Testing;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\SchemaTable;

/**
 * Laravel's DatabaseTruncation: migrate the database on the first test and
 * truncate its tables before each later one. Hack differences:
 * - Laravel's optional $connectionsToTruncate, $tablesToTruncate and
 *   $exceptTables properties are methods to override.
 * - The migrations table excluded by default is this port's
 *   lara_migrations (and Laravel's migrations), as there is no
 *   database.migrations config.
 * - Each table is checked for rows and emptied with its own statements
 *   (DELETE on SQLite, TRUNCATE TABLE on MySQL), rather than one
 *   subquery per chunk of tables.
 */
trait DatabaseTruncation
    implements \HackCompat\Testing\TruncatesDatabaseTables {
    require extends TestCase;
    use Traits\CanConfigureMigrationCommands;

    // The cached names of the database tables for each connection.
    protected static dict<string, vec<SchemaTable>> $allTables = dict[];

    // Truncate the database tables for all configured connections.
    public async function truncateDatabaseTables(): Awaitable<void> {
        $this->beforeTruncatingDatabase();
        if (!RefreshDatabaseState::$migrated) {
            await $this->artisan('migrate:fresh', $this->migrateFreshUsing())
                ->assertSuccessful()
                ->run();
            RefreshDatabaseState::$migrated = true;
            return;
        }
        await $this->truncateTablesForAllConnections();
        $seeder = $this->seeder();
        if ($seeder is nonnull)
            await $this->artisan('db:seed', vec['--class='.$seeder])->run();
        else if ($this->shouldSeed())
            await $this->artisan('db:seed')->run();
        $this->afterTruncatingDatabase();
    }

    // Truncate the database tables for all configured connections.
    protected async function truncateTablesForAllConnections(
    ): Awaitable<void> {
        foreach ($this->connectionsToTruncate() as $name) {
            $connection = $this->getConnection($name);
            await $connection->getSchemaBuilder()->withoutForeignKeyConstraints(
                () ==> $this->truncateTablesForConnection($connection, $name),
            );
        }
    }

    // Truncate the database tables for the given database connection.
    protected async function truncateTablesForConnection(
        Connection $connection,
        ?string $name,
    ): Awaitable<void> {
        $dispatcher = $connection->getEventDispatcher();
        $connection->unsetEventDispatcher();
        try {
            $tables =
                await $this->getAllTablesForConnection($connection, $name);
            $only = $this->tablesToTruncate($connection, $name);
            if ($only is nonnull) {
                $tables = Vec\filter(
                    $tables,
                    $table ==> $this->tableExistsIn($table, $only),
                );
            } else {
                $except = $this->exceptTables($connection, $name);
                $tables = Vec\filter(
                    $tables,
                    $table ==> !$this->tableExistsIn($table, $except),
                );
            }
            foreach ($tables as $table) {
                $identifier = \Hacklar\Sql::identifier($table['name']);
                $rows = await $connection->select(
                    \Hacklar\Sql::raw('SELECT 1 FROM ')
                        ->then($identifier)
                        ->then(\Hacklar\Sql::raw(' LIMIT 1')),
                );
                if (C\is_empty($rows)) continue;
                await $connection->statement(
                    $connection->dialect() === \Hacklar\Dialect::MYSQL
                        ? \Hacklar\Sql::raw('TRUNCATE TABLE ')->then(
                            $identifier,
                        )
                        : \Hacklar\Sql::raw('DELETE FROM ')->then($identifier),
                );
            }
        } finally {
            if ($dispatcher is nonnull)
                $connection->setEventDispatcher($dispatcher);
        }
    }

    // Get all the tables that belong to the connection.
    protected async function getAllTablesForConnection(
        Connection $connection,
        ?string $name,
    ): Awaitable<vec<SchemaTable>> {
        $key = $name ?? '';
        $cached = static::$allTables[$key] ?? null;
        if ($cached is nonnull) return $cached;
        $tables = await $connection->getSchemaBuilder()->getTables();
        static::$allTables[$key] = $tables;
        return $tables;
    }

    // Determine if a table exists in the given list, with or without its
    // schema.
    protected function tableExistsIn(
        SchemaTable $table,
        vec<string> $tables,
    ): bool {
        return $table['schema'] is nonnull
            ? C\contains($tables, $table['name']) ||
            C\contains($tables, $table['schema_qualified_name'])
            : C\contains($tables, $table['name']);
    }

    // The database connections that should have their tables truncated;
    // null is the default connection.
    protected function connectionsToTruncate(): vec<?string> {
        return vec[null];
    }

    // The tables that should be truncated, or null for all of them.
    protected function tablesToTruncate(
        Connection $_connection,
        ?string $_connectionName,
    ): ?vec<string> {
        return null;
    }

    // The tables that should not be truncated.
    protected function exceptTables(
        Connection $_connection,
        ?string $_connectionName,
    ): vec<string> {
        return vec['lara_migrations', 'migrations'];
    }

    // Perform any work that should take place before the database has
    // started truncating.
    protected function beforeTruncatingDatabase(): void {}

    // Perform any work that should take place once the database has
    // finished truncating.
    protected function afterTruncatingDatabase(): void {}
}
