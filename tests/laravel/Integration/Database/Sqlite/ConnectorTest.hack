namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{ConnectionConfig, SQLiteConnection};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\SQLiteBuilder;

/**
 * Port of laravel/framework tests/Integration/Database/Sqlite/ConnectorTest.php.
 *
 * Connections are built from the configuration with SQLiteConnector
 * rather than DB::build(), and the secondary database is a file under the
 * temp directory, created and dropped with the schema builder.
 *
 * Hack-forced differences:
 * - The connector sets PDO's timeout to 0 so lock waits fail fast, so an
 *   unconfigured busy_timeout reads 0 where PHP's PDO default reads 60000.
 */
final class ConnectorTest extends TestCase {
    private static async function schema(
        ConnectionConfig $config,
    ): Awaitable<SQLiteBuilder> {
        $driver = await (new SQLiteConnector())->connect($config);
        $connection = new SQLiteConnection(
            $driver,
            (string)($config['database'] ?? ''),
            '',
            $config,
        );
        return $connection->getSchemaBuilder() as SQLiteBuilder;
    }

    public async function testConnectionConfigurations(): Awaitable<void> {
        $databasePath =
            \sys_get_temp_dir().'/hacklar-connector-'.\getmypid().'.sqlite';
        $memory = await self::schema(
            dict['driver' => 'sqlite', 'database' => ':memory:'],
        );
        self::assertTrue(await $memory->createDatabase($databasePath));

        try {
            self::assertSame(0, await $memory->pragma('foreign_keys'));
            self::assertSame(0, await $memory->pragma('busy_timeout'));
            self::assertSame('memory', await $memory->pragma('journal_mode'));
            self::assertSame(2, await $memory->pragma('synchronous'));

            $schema = await self::schema(dict[
                'driver' => 'sqlite',
                'database' => $databasePath,
                'foreign_key_constraints' => true,
                'busy_timeout' => 12345,
                'journal_mode' => 'wal',
                'synchronous' => 'normal',
                'pragmas' => dict['query_only' => true],
            ]);

            self::assertSame(1, await $schema->pragma('foreign_keys'));
            self::assertSame(12345, await $schema->pragma('busy_timeout'));
            self::assertSame('wal', await $schema->pragma('journal_mode'));
            self::assertSame(1, await $schema->pragma('synchronous'));
            self::assertSame(1, await $schema->pragma('query_only'));

            await $schema->pragma('foreign_keys', 0);
            await $schema->pragma('busy_timeout', 54321);
            await $schema->pragma('journal_mode', 'delete');
            await $schema->pragma('synchronous', 0);

            self::assertSame(0, await $schema->pragma('foreign_keys'));
            self::assertSame(54321, await $schema->pragma('busy_timeout'));
            self::assertSame('delete', await $schema->pragma('journal_mode'));
            self::assertSame(0, await $schema->pragma('synchronous'));
        } finally {
            await $memory->dropDatabaseIfExists($databasePath);
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_connector_test(
): Awaitable<void> {
    await (new ConnectorTest())->run();
}
