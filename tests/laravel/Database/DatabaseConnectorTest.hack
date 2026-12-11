namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\ConnectionConfig;
use type Illuminate\Database\Connectors\{MySqlConnector, SQLiteConnector};

/**
 * Port of laravel/framework tests/Database/DatabaseConnectorTest.php.
 *
 * The MySQL connector opens HHVM's async client with the host, port and
 * database directly, so no DSN is built and no `use` statement is run;
 * the MySQL cases connect to the MySQL suite's server (they return early
 * on SQLite) and read back the selected database and the session's
 * charset, collation and isolation level, in place of the PDO double's
 * expected statements. The SQLite cases connect for real (the file case
 * to a temp file, since PDO cannot open a directory) and check the
 * database answers.
 *
 * Left out:
 * - The unix_socket row of mySqlConnectProvider: the async client does
 *   not connect through a socket.
 * - The PostgreSQL and SQL Server cases: those drivers are not ported.
 */
final class DatabaseConnectorTest extends TestCase {
    public function testOptionResolution(): void {
        $connector = new SQLiteConnector();
        $connector->setDefaultOptions(dict[0 => 'foo', 1 => 'bar']);
        self::assertEquals(
            dict[0 => 'baz', 1 => 'bar', 2 => 'boom'],
            $connector->getOptions(
                dict['options' => dict[0 => 'baz', 2 => 'boom']],
            ),
        );
    }

    public async function testMySqlConnectCallsCreateConnectionWithProperArguments(
    ): Awaitable<void> {
        if (!self::mysql()) return;
        $driver = await (new MySqlConnector())->connect(self::mysqlConfig(dict[
            'collation' => 'utf8mb4_unicode_ci',
            'charset' => 'utf8mb4',
        ]));
        $row = await self::row(
            $driver,
            Sql::raw(
                'SELECT DATABASE() AS db, @@character_set_connection AS charset, @@collation_connection AS collation',
            ),
        );
        self::assertSame(
            \App\setting('DB_DATABASE', 'larahack'),
            $row['db'] ?? null,
        );
        self::assertSame('utf8mb4', $row['charset'] ?? null);
        self::assertSame('utf8mb4_unicode_ci', $row['collation'] ?? null);
    }

    public async function testMySqlConnectCallsCreateConnectionWithIsolationLevel(
    ): Awaitable<void> {
        if (!self::mysql()) return;
        $driver = await (new MySqlConnector())->connect(self::mysqlConfig(dict[
            'collation' => 'utf8mb4_unicode_ci',
            'charset' => 'utf8mb4',
            'isolation_level' => 'READ COMMITTED',
        ]));
        $row = await self::row(
            $driver,
            Sql::raw(
                'SELECT @@transaction_isolation AS isolation, @@collation_connection AS collation',
            ),
        );
        self::assertSame('READ-COMMITTED', $row['isolation'] ?? null);
        self::assertSame('utf8mb4_unicode_ci', $row['collation'] ?? null);
    }

    private static function mysql(): bool {
        return \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    }

    private static function mysqlConfig(
        ConnectionConfig $extra,
    ): ConnectionConfig {
        return \HH\Lib\Dict\merge(
            dict[
                'host' => \App\setting('DB_HOST', '127.0.0.1'),
                'port' => \App\setting('DB_PORT', '3306'),
                'database' => \App\setting('DB_DATABASE', 'larahack'),
                'username' => \App\setting('DB_USERNAME', ''),
                'password' => \App\setting('DB_PASSWORD', ''),
            ],
            $extra,
        );
    }

    private static async function row(
        \Hacklar\Driver $driver,
        Sql $query,
    ): Awaitable<dict<string, ?string>> {
        $row = (await $driver->execute($query))['rows'][0] ?? dict[];
        return \HH\Lib\Dict\map($row, $v ==> $v is null ? null : (string)$v);
    }

    public async function testSQLiteMemoryDatabasesMayBeConnectedTo(
    ): Awaitable<void> {
        $driver = await (new SQLiteConnector())
            ->connect(dict['database' => ':memory:']);
        $result = await $driver->execute(Sql::raw('SELECT 1 AS one'));
        self::assertEquals(1, $result['rows'][0]['one'] ?? null);
    }

    public async function testSQLiteNamedMemoryDatabasesMayBeConnectedTo(
    ): Awaitable<void> {
        $config = dict['database' => 'file:mydb?mode=memory&cache=shared'];
        $first = await (new SQLiteConnector())->connect($config);
        await $first->execute(Sql::raw('CREATE TABLE shared (id INTEGER)'));
        $second = await (new SQLiteConnector())->connect($config);
        $result = await $second->execute(
            Sql::raw("SELECT name FROM sqlite_master WHERE name = 'shared'"),
        );
        self::assertSame('shared', $result['rows'][0]['name'] ?? null);
    }

    public async function testSQLiteFileDatabasesMayBeConnectedTo(
    ): Awaitable<void> {
        $path = \sys_get_temp_dir().'/hacklar-connector-file-'.\getmypid();
        \file_put_contents($path, '');
        try {
            $driver = await (new SQLiteConnector())
                ->connect(dict['database' => $path]);
            await $driver->execute(Sql::raw('CREATE TABLE t (id INTEGER)'));
            self::assertTrue(\filesize($path) > 0);
        } finally {
            \unlink($path);
        }
    }
}

<<__EntryPoint>>
async function laravel_database_connector_test(): Awaitable<void> {
    await (new DatabaseConnectorTest())->run();
}
