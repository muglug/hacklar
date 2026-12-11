namespace Hacklar\Test\Laravel\Foundation\Testing;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Connection;
use type Illuminate\Foundation\Testing\{
    DatabaseTruncation,
    RefreshDatabaseState,
};

/**
 * Port of laravel/framework tests/Foundation/Testing/DatabaseTruncationTest.php.
 *
 * Laravel arranges a mocked connection and records the truncated tables;
 * here the tables exist in an in-memory SQLite database with a row each,
 * and the test reads which ones were emptied. Laravel's $tablesToTruncate
 * and $exceptTables properties are read through the method overrides.
 * Each test has a new in-memory database, so tearDown() clears the
 * migrated flag and the trait migrates before every test; each test then
 * calls truncateTablesForConnection() itself.
 *
 * Left out:
 * - The schema-qualified, table-prefix and PostgreSQL search-path cases:
 *   SQLite has no schemas or search path, and connections have no table
 *   prefix.
 *
 * Left out by name:
 * - Schema-qualified, table-prefix, PostgreSQL search-path and chunked
 *   truncation cases (SQLite has no schemas or search path, and connections
 *   have no table prefix): testTruncateTablesWithSchema,
 *   testTruncateTablesWithSchemaTablesToTruncateProperty,
 *   testTruncateTablesWithSchemaAndExceptTablesProperty,
 *   testTruncateTablesWithConnectionPrefix,
 *   testTruncateTablesOnPgsqlWithSearchPath, testTruncateTablesInChunks.
 */
final class DatabaseTruncationTest extends DatabaseApplicationTestCase {
    use DatabaseTruncation;

    private ?vec<string> $tablesToTruncate = null;
    private ?vec<string> $exceptTables = null;

    <<__Override>>
    protected function tearDown(): void {
        RefreshDatabaseState::$migrated = false;
        static::$allTables = dict[];
        $this->tablesToTruncate = null;
        $this->exceptTables = null;
    }

    <<__Override>>
    protected function tablesToTruncate(
        Connection $_connection,
        ?string $_connectionName,
    ): ?vec<string> {
        return $this->tablesToTruncate;
    }

    <<__Override>>
    protected function exceptTables(
        Connection $connection,
        ?string $connectionName,
    ): vec<string> {
        return Vec\concat(
            $this->exceptTables ?? vec[],
            vec['lara_migrations', 'migrations'],
        );
    }

    private async function arrangeConnection(): Awaitable<Connection> {
        $connection = $this->getConnection();
        foreach (vec['migrations', 'foo', 'bar', 'baz'] as $table) {
            await $connection->statement(
                \Hacklar\Sql::raw('CREATE TABLE ')
                    ->then(\Hacklar\Sql::identifier($table))
                    ->then(\Hacklar\Sql::raw(' (id INTEGER PRIMARY KEY)')),
            );
            await $connection->statement(
                \Hacklar\Sql::raw('INSERT INTO ')
                    ->then(\Hacklar\Sql::identifier($table))
                    ->then(\Hacklar\Sql::raw(' (id) VALUES (1)')),
            );
        }
        return $connection;
    }

    private async function truncatedTables(
        Connection $connection,
    ): Awaitable<vec<string>> {
        $truncated = vec[];
        foreach (vec['migrations', 'foo', 'bar', 'baz'] as $table) {
            $rows = await $connection->select(
                \Hacklar\Sql::raw('SELECT id FROM ')
                    ->then(\Hacklar\Sql::identifier($table)),
            );
            if (C\is_empty($rows)) $truncated[] = $table;
        }
        return $truncated;
    }

    public async function testTruncateTables(): Awaitable<void> {
        $connection = await $this->arrangeConnection();
        await $this->truncateTablesForConnection($connection, 'test');
        self::assertEquals(
            vec['foo', 'bar', 'baz'],
            await $this->truncatedTables($connection),
        );
    }

    public async function testTruncateTablesWithTablesToTruncateProperty(
    ): Awaitable<void> {
        $this->tablesToTruncate = vec['foo', 'bar', 'qux'];
        $connection = await $this->arrangeConnection();
        await $this->truncateTablesForConnection($connection, 'test');
        self::assertEquals(
            vec['foo', 'bar'],
            await $this->truncatedTables($connection),
        );
    }

    public async function testTruncateTablesWithExceptTablesProperty(
    ): Awaitable<void> {
        $this->exceptTables = vec['baz', 'qux'];
        $connection = await $this->arrangeConnection();
        await $this->truncateTablesForConnection($connection, 'test');
        self::assertEquals(
            vec['foo', 'bar'],
            await $this->truncatedTables($connection),
        );
    }

    public async function testTheMigrationsTableIsKeptByDefault(
    ): Awaitable<void> {
        await $this->truncateTablesForAllConnections();
        await $this->assertDatabaseCount('lara_migrations', 1);
    }
}

// Runs DatabaseTruncation's first-run migration through the console.
final class DatabaseTruncationMigratesTest extends DatabaseApplicationTestCase {
    use DatabaseTruncation;

    public async function testTheFirstRunMigrates(): Awaitable<void> {
        await $this->assertDatabaseEmpty('users');
        self::assertTrue(RefreshDatabaseState::$migrated);
        RefreshDatabaseState::$migrated = false;
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_database_truncation_test(
): Awaitable<void> {
    await (new DatabaseTruncationTest())->run();
    await (new DatabaseTruncationMigratesTest())->run();
}
