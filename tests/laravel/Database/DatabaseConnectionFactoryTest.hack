namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Database\SQLiteDriver;
use type Illuminate\Container\Container;
use type Illuminate\Database\{
    Connection,
    ConnectionConfig,
    QueryException,
    SQLiteConnection,
};
use type Illuminate\Database\Connectors\{ConnectionFactory, SQLiteConnector};

/**
 * Port of laravel/framework tests/Database/DatabaseConnectionFactoryTest.php.
 *
 * Connections are built with ConnectionFactory directly rather than
 * through Capsule\Manager, which is not ported. A read/write
 * configuration gives two connections here: make() returns the write side
 * and makeRead() the read side, which DatabaseManager::add() pairs. The
 * driver is a Hacklar\Driver rather than a PDO instance. The replica case
 * runs on SQLite replicas told apart by their database file instead of
 * a PostgreSQL connector double.
 *
 * Left out:
 * - testConnectionFromUrlHasProperConfig: it needs a MySQL server, as
 *   connections are opened when made.
 * - testSingleConnectionNotCreatedUntilNeeded,
 *   testReadWriteConnectionsNotCreatedUntilNeeded: drivers are opened
 *   when the connection is made, not lazily.
 * - testCustomConnectorsCanBeResolvedViaContainer: the typed container has
 *   no string "db.connector.<driver>" bindings; Connection::resolverFor()
 *   is the extension point.
 * - testSqlServerDsnFromEnvironmentOverridesPhpUnitConfiguredDriver and
 *   the PostgreSQL direct and pooled cases: SQL Server and PostgreSQL are
 *   not supported.
 */
final class DatabaseConnectionFactoryTest extends TestCase {
    private static function factory(): ConnectionFactory {
        return new ConnectionFactory(new Container());
    }

    private static function sqlite(): ConnectionConfig {
        return dict['driver' => 'sqlite', 'database' => ':memory:'];
    }

    private static function readWrite(): ConnectionConfig {
        return dict[
            'driver' => 'sqlite',
            'read' => dict['database' => ':memory:'],
            'write' => dict['database' => ':memory:'],
        ];
    }

    private static async function value(
        Connection $connection,
        string $pragma,
        string $column,
    ): Awaitable<mixed> {
        $row = await $connection->selectOne(
            Sql::raw('PRAGMA ')->then(Sql::identifier($pragma)),
        );
        return ($row ?? dict[])[$column] ?? null;
    }

    public async function testConnectionCanBeCreated(): Awaitable<void> {
        $factory = self::factory();
        $default = await $factory->make(self::sqlite(), 'default');
        $url = await $factory->make(dict['url' => 'sqlite:///:memory:'], 'url');
        $write = await $factory->make(self::readWrite(), 'read_write');
        $read = await $factory->makeRead(self::readWrite(), 'read_write');

        self::assertInstanceOf(SQLiteConnection::class, $default);
        self::assertInstanceOf(SQLiteDriver::class, $default->getPdo());
        self::assertInstanceOf(SQLiteDriver::class, $default->getReadPdo());
        self::assertInstanceOf(SQLiteDriver::class, $url->getPdo());
        self::assertInstanceOf(SQLiteDriver::class, $write->getPdo());
        self::assertInstanceOf(SQLiteDriver::class, $read?->getPdo());
        self::assertSame(
            'read_write::write',
            $write->getNameWithReadWriteType(),
        );
        self::assertSame(
            'read_write::read',
            $read?->getNameWithReadWriteType(),
        );
        self::assertSame('url', $url->getName());
    }

    public async function testReadWriteConnectionSetsReadPdoConfig(
    ): Awaitable<void> {
        $read = await self::factory()->makeRead(self::readWrite(), 'rw');

        $config = $read?->getConfig();
        invariant($config is dict<_, _>, 'the read configuration');
        self::assertNotEmpty($config);
        self::assertArrayHasKey('database', $config);
        self::assertSame(':memory:', $read?->getConfig('database'));
        self::assertArrayNotHasKey('read', $config);
        self::assertArrayNotHasKey('write', $config);
    }

    public async function testQueryExceptionReportsTheReplicaUsedByTheReadConnection(
    ): Awaitable<void> {
        $replicas = vec[
            \sys_get_temp_dir().'/hacklar-replica-a-'.\getmypid().'.sqlite',
            \sys_get_temp_dir().'/hacklar-replica-b-'.\getmypid().'.sqlite',
        ];
        foreach ($replicas as $replica)
            \touch($replica);
        try {
            $read = await self::factory()->makeRead(
                dict[
                    'driver' => 'sqlite',
                    'read' => vec[
                        dict['database' => $replicas[0]],
                        dict['database' => $replicas[1]],
                    ],
                    'write' => dict['database' => ':memory:'],
                ],
                'sqlite',
            );
            invariant($read is nonnull, 'read connection');
            $details = shape();
            try {
                await $read->select(
                    Sql::raw('SELECT * FROM doesnt_exist_table'),
                );
            } catch (QueryException $e) {
                $details = $e->getConnectionDetails();
            }

            self::assertSame(
                $read->getConfig('database'),
                $details['database'] ?? null,
            );
            self::assertContains($details['database'] ?? null, $replicas);
        } finally {
            foreach ($replicas as $replica)
                \unlink($replica);
        }
    }

    public async function testNonPostgresDirectConfigurationIsIgnored(
    ): Awaitable<void> {
        $connection = await self::factory()->make(
            dict[
                'driver' => 'sqlite',
                'database' => ':memory:',
                'direct' => dict['database' => ':memory:'],
            ],
            'sqlite_direct',
        );

        self::assertFalse($connection->hasDirectConnection());
    }

    public function testIfDriverIsntSetExceptionIsThrown(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> self::factory()->createConnector(dict['0' => 'foo']),
            'A driver must be specified.',
        );
    }

    public function testExceptionIsThrownOnUnsupportedDriver(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> self::factory()->createConnector(dict['driver' => 'foo']),
            'Unsupported driver [foo].',
        );
    }

    public async function testSqliteForeignKeyConstraints(): Awaitable<void> {
        $factory = self::factory();
        $default = await $factory->make(self::sqlite(), 'default');
        $constraints = await $factory->make(
            dict['url' => 'sqlite:///:memory:?foreign_key_constraints=true'],
            'constraints_set',
        );

        self::assertEquals(
            0,
            await self::value($default, 'foreign_keys', 'foreign_keys'),
        );
        self::assertEquals(
            1,
            await self::value($constraints, 'foreign_keys', 'foreign_keys'),
        );
    }

    public async function testSqliteBusyTimeout(): Awaitable<void> {
        $factory = self::factory();
        $default = await $factory->make(self::sqlite(), 'default');
        $timeout = await $factory->make(
            dict['url' => 'sqlite:///:memory:?busy_timeout=1234'],
            'busy_timeout_set',
        );

        self::assertNotEquals(
            1234,
            await self::value($default, 'busy_timeout', 'timeout'),
        );
        self::assertEquals(
            1234,
            await self::value($timeout, 'busy_timeout', 'timeout'),
        );
    }

    public async function testSqliteSynchronous(): Awaitable<void> {
        $factory = self::factory();
        $default = await $factory->make(self::sqlite(), 'default');
        $synchronous = await $factory->make(
            dict['url' => 'sqlite:///:memory:?synchronous=NORMAL'],
            'synchronous_set',
        );

        self::assertEquals(
            2,
            await self::value($default, 'synchronous', 'synchronous'),
        );
        self::assertEquals(
            1,
            await self::value($synchronous, 'synchronous', 'synchronous'),
        );
    }

    // Added: SQLiteConnector::connect() rejects a missing database file.
    public async function testMissingSqliteDatabaseIsReported(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            \Illuminate\Database\SQLiteDatabaseDoesNotExistException::class,
            () ==> (new SQLiteConnector())->connect(
                dict['database' => '/no/such/hacklar.sqlite'],
            ),
        );
    }
}

<<__EntryPoint>>
async function database_connection_factory_test(): Awaitable<void> {
    await (new DatabaseConnectionFactoryTest())->run();
}
