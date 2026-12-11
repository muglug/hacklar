namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Database\{
    ConnectionDispatchedEvent,
    DatabaseManager,
    DatabaseTransactionsManager,
    SQLiteConnection,
};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Events\ConnectionEstablished;
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Database/DatabaseManagerTest.php.
 *
 * The manager is final, so the cases call its public API rather than a
 * subclass exposing the protected methods. Connections are opened from
 * the configuration with connectUsing() and reconnect(), since opening a
 * driver is async and connection() does not open one. Connection names
 * are strings, as the manager takes no enums.
 *
 * Left out:
 * - testSetPdoForDirectTypeSetsReadAndWritePdosToDirectPdo,
 *   testRefreshPdoConnectionsRefreshesDirectPdo: there is no PostgreSQL
 *   direct connection; the added reconnect case covers refreshing.
 */
// Laravel's DatabaseManagerTestManager: exposes parseConnectionName.
final class DatabaseManagerTestManager extends DatabaseManager {
    public function parseConnectionNamePublic(string $name): (string, ?string) {
        return $this->parseConnectionName($name);
    }
}

final class DatabaseManagerTest extends TestCase {
    private static function manager(
        dict<string, mixed> $database = dict[],
        ?EventFake<ConnectionDispatchedEvent> $events = null,
    ): (DatabaseManagerTestManager, Container) {
        $container = new Container();
        $container->instance<Repository>(
            new Repository(dict['database' => $database]),
        );
        return tuple(
            new DatabaseManagerTestManager($container, null, $events),
            $container,
        );
    }

    public function testParseConnectionNameRecognizesDirectType(): void {
        list($manager, $_) = self::manager();
        self::assertSame(
            tuple('pgsql', 'direct'),
            $manager->parseConnectionNamePublic('pgsql::direct'),
        );
        self::assertSame(
            tuple('pgsql', 'read'),
            $manager->parseConnectionNamePublic('pgsql::read'),
        );
        self::assertSame(
            tuple('pgsql', null),
            $manager->parseConnectionNamePublic('pgsql'),
        );
    }

    public function testSetDefaultConnectionAcceptsEnums(): void {
        list($manager, $_) = self::manager(dict['default' => 'sqlite']);
        self::assertSame('sqlite', $manager->getDefaultConnection());
        $manager->setDefaultConnection('reporting');
        self::assertSame('reporting', $manager->getDefaultConnection());
        $manager->setDefaultConnection('analytics');
        self::assertSame('analytics', $manager->getDefaultConnection());
    }

    public async function testUsingConnectionAcceptsEnumsAndRestoresTheDefaultConnection(
    ): Awaitable<void> {
        list($manager, $_) = self::manager(dict['default' => 'sqlite']);
        $default = await $manager->usingConnection(
            'reporting',
            async () ==> $manager->getDefaultConnection(),
        );
        self::assertSame('reporting', $default);
        self::assertSame('sqlite', $manager->getDefaultConnection());
    }

    // Added: reconnect() opens a configured connection, configured as
    // Laravel's are, and fires ConnectionEstablished.
    public async function testReconnectOpensAConfiguredConnection(
    ): Awaitable<void> {
        $events = new EventFake<ConnectionDispatchedEvent>();
        list($manager, $container) = self::manager(
            dict[
                'default' => 'main',
                'connections' => dict[
                    'main' =>
                        dict['driver' => 'sqlite', 'database' => ':memory:'],
                ],
            ],
            $events,
        );
        $transactions = new DatabaseTransactionsManager();
        $container->instance<DatabaseTransactionsManager>($transactions);

        $connection = await $manager->reconnect();
        $writer = $connection->writer();
        self::assertInstanceOf(SQLiteConnection::class, $writer);
        self::assertSame('main', $writer->getName());
        self::assertSame($connection, $manager->connection('main'));
        $events->assertDispatched<ConnectionEstablished>(
            $event ==> $event->connectionName === 'main',
        );
        await $writer->beginTransaction();
        self::assertCount(1, $transactions->getPendingTransactions());
        await $writer->rollBack();
    }

    // Added: reconnecting an open connection gives it a fresh driver and
    // keeps the Connection.
    public async function testReconnectRefreshesTheDriverOfAnOpenConnection(
    ): Awaitable<void> {
        list($manager, $_) = self::manager(dict[
            'connections' => dict[
                'main' => dict['driver' => 'sqlite', 'database' => ':memory:'],
            ],
        ]);
        $writer = (await $manager->reconnect('main'))->writer();
        $driver = $writer->getPdo();
        await $writer->statement(Sql::raw('CREATE TABLE t (id INTEGER)'));

        $again = (await $manager->reconnect('main'))->writer();
        self::assertSame($writer, $again);
        self::assertNotSame($driver, $writer->getPdo());
        // A fresh in-memory database has no table t.
        self::assertSame(
            vec[],
            await $writer->select(
                Sql::raw("SELECT name FROM sqlite_master WHERE name = 't'"),
            ),
        );
    }

    // Added: a disconnected connection reopens through the manager's
    // reconnector on its next statement.
    public async function testDisconnectedConnectionReconnectsOnNextStatement(
    ): Awaitable<void> {
        list($manager, $_) = self::manager(dict[
            'connections' => dict[
                'main' => dict['driver' => 'sqlite', 'database' => ':memory:'],
            ],
        ]);
        $writer = (await $manager->reconnect('main'))->writer();
        $driver = $writer->getPdo();
        await $manager->disconnect('main');
        self::assertSame('1', await $writer->scalar(Sql::raw('SELECT 1')));
        self::assertNotSame($driver, $writer->getPdo());
    }

    // Added: build() names a dynamic connection from its configuration,
    // and connectUsing() refuses a name in use unless forced.
    public async function testBuildAndConnectUsing(): Awaitable<void> {
        list($manager, $_) = self::manager();
        $config = dict['driver' => 'sqlite', 'database' => ':memory:'];
        $name = DatabaseManager::calculateDynamicConnectionName($config);
        self::assertSame(
            'dynamic_'.\md5('driversqlitedatabase:memory:'),
            $name,
        );
        $built = await $manager->build($config);
        self::assertSame($name, $built->writer()->getName());

        await $manager->connectUsing('other', $config);
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $manager->connectUsing('other', $config),
            'Cannot establish connection [other] because another connection with that name already exists.',
        );
        $replaced = await $manager->connectUsing('other', $config, true);
        self::assertSame($replaced, $manager->connection('other'));
    }

    // Added: an extension registered for a name or driver opens the
    // connection, and forgetExtension() removes it.
    public async function testExtensionsOpenConnections(): Awaitable<void> {
        list($manager, $_) = self::manager(dict[
            'connections' => dict[
                'main' => dict['driver' => 'custom', 'database' => ':memory:'],
            ],
        ]);
        $calls = new Ref(vec[]);
        $manager->extend('custom', async ($config, $name) ==> {
            $calls->value[] = $name;
            return await SQLiteConnector::open(
                (string)($config['database'] ?? ''),
            );
        });
        $writer = (await $manager->reconnect('main'))->writer();
        self::assertSame(vec['main'], $calls->value);
        self::assertSame('main', $writer->getName());

        $manager->forgetExtension('custom');
        await $manager->purge('main');
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $manager->reconnect('main'),
            'Unsupported driver [custom].',
        );
    }

    // Added: an unknown connection is not configured.
    public async function testUnconfiguredConnectionThrows(): Awaitable<void> {
        list($manager, $_) = self::manager();
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $manager->reconnect('missing'),
            'Database connection [missing] not configured.',
        );
    }
}

<<__EntryPoint>>
async function database_manager_test(): Awaitable<void> {
    await (new DatabaseManagerTest())->run();
}
