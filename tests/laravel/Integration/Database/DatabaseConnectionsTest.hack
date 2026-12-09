namespace Hacklar\Test\Laravel\Integration\Database;

use namespace HH\Lib\Vec;
use type Hacklar\{ReadWriteConnection, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Database\{
    Connection,
    ConnectionDispatchedEvent,
    DatabaseManager,
    QueryException,
    SQLiteConnection,
};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Events\{ConnectionEstablished, QueryExecuted};
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Integration/Database/DatabaseConnectionsTest.php.
 *
 * The application's DatabaseManager and DB facade become a manager over a
 * container holding the configuration, with an events dispatcher where a
 * case listens for ConnectionEstablished. A connection with read and
 * write configuration is a ReadWriteConnection pair of two Connections:
 * DB::connection('sqlite')->statement() runs on its writer and select()
 * on its reader, and each side keeps its own query log, so the logged
 * readWriteType is checked per side. The SQLite driver returns COUNT(*)
 * as the string '1'.
 *
 * Left out:
 * - The 'sqlite::read' and 'sqlite::write' rows of readWriteExpectations:
 *   the manager hands out the pair by name, and its sides are reached with
 *   reader() and writer() (as testQueryExceptionsProviderReadWriteType
 *   does) instead of by a "::read" or "::write" name.
 * - testQueryInEventListenerCannotInterfereWithReadWriteType: listen()
 *   callbacks are synchronous and cannot run a query, which is async.
 */
final class DatabaseConnectionsTest extends TestCase {
    private static function manager(
        dict<string, mixed> $connections = dict[],
        ?Dispatcher<ConnectionDispatchedEvent> $events = null,
    ): DatabaseManager {
        $container = new Container();
        $container->instance<Repository>(new Repository(dict[
            'database' => dict['connections' => $connections],
        ]));
        return new DatabaseManager($container, null, $events);
    }

    public async function testBuildDatabaseConnection(): Awaitable<void> {
        $manager = self::manager();

        $connection = await $manager->build(dict[
            'driver' => 'sqlite',
            'database' => ':memory:',
        ]);

        self::assertInstanceOf(SQLiteConnection::class, $connection->writer());
    }

    public async function testEstablishDatabaseConnection(): Awaitable<void> {
        $manager = self::manager();

        $connection = (
            await $manager->connectUsing('my-phpunit-connection', dict[
                'driver' => 'sqlite',
                'database' => ':memory:',
            ])
        )->writer();

        await $connection->statement(
            Sql::raw('CREATE TABLE test_1 (id INTEGER PRIMARY KEY)'),
        );

        await $connection->statement(
            Sql::raw('INSERT INTO test_1 (id) VALUES (1)'),
        );

        $result = await $connection->selectOne(
            Sql::raw('SELECT COUNT(*) as total FROM test_1'),
        );

        self::assertSame('1', $result['total'] ?? null);
    }

    public async function testThrowExceptionIfConnectionAlreadyExists(
    ): Awaitable<void> {
        $manager = self::manager();

        await $manager->connectUsing('my-phpunit-connection', dict[
            'driver' => 'sqlite',
            'database' => ':memory:',
        ]);

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $manager->connectUsing('my-phpunit-connection', dict[
                'driver' => 'sqlite',
                'database' => ':memory:',
            ]),
        );
    }

    public async function testOverrideExistingConnection(): Awaitable<void> {
        $manager = self::manager();

        $connection = (
            await $manager->connectUsing('my-phpunit-connection', dict[
                'driver' => 'sqlite',
                'database' => ':memory:',
            ])
        )->writer();

        await $connection->statement(
            Sql::raw('CREATE TABLE test_1 (id INTEGER PRIMARY KEY)'),
        );

        $resultBeforeOverride = await $connection->select(
            Sql::raw("SELECT name FROM sqlite_master WHERE type='table';"),
        );

        $connection = (
            await $manager->connectUsing(
                'my-phpunit-connection',
                dict['driver' => 'sqlite', 'database' => ':memory:'],
                true,
            )
        )->writer();

        // After purging a connection of a :memory: SQLite database
        // anything that was created before the override will no
        // longer be available. It's a new and fresh database
        $resultAfterOverride = await $connection->select(
            Sql::raw("SELECT name FROM sqlite_master WHERE type='table';"),
        );

        self::assertSame('test_1', $resultBeforeOverride[0]['name'] ?? null);

        self::assertEmpty($resultAfterOverride);
    }

    public async function testEstablishingAConnectionWillDispatchAnEvent(
    ): Awaitable<void> {
        $dispatcher = new Dispatcher<ConnectionDispatchedEvent>();

        $event = new Ref<?ConnectionEstablished>(null);

        $dispatcher->listen(async ($e) ==> {
            if ($e is ConnectionEstablished) $event->value = $e;
        });

        $manager = self::manager(dict[], $dispatcher);

        await $manager->connectUsing('my-phpunit-connection', dict[
            'driver' => 'sqlite',
            'database' => ':memory:',
        ]);

        self::assertInstanceOf(
            ConnectionEstablished::class,
            $event->value,
            'Expected the ConnectionEstablished event to be dispatched when establishing a connection.',
        );

        self::assertSame(
            'my-phpunit-connection',
            $event->value?->connectionName,
        );
    }

    public async function testTablePrefix(): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $db->setTablePrefix('prefix_');
        self::assertSame('prefix_', $db->getTablePrefix());

        await $db->withoutTablePrefix(async ($connection) ==> {
            self::assertSame('', $connection->getTablePrefix());
        });

        self::assertSame('prefix_', $db->getTablePrefix());

        $db->setTablePrefix('');
        self::assertSame('', $db->getTablePrefix());
    }

    public async function testDynamicConnectionDoesntFailOnReconnect(
    ): Awaitable<void> {
        $manager = self::manager();
        await $manager->build(dict[
            'name' => 'projects',
            'driver' => 'sqlite',
            'database' => ':memory:',
        ]);

        $connection = await $manager->reconnect('projects');

        self::assertSame('projects', $connection->writer()->getName());
    }

    public async function testDynamicConnectionWithNoNameDoesntFailOnReconnect(
    ): Awaitable<void> {
        $manager = self::manager();
        $connection = await $manager->build(dict[
            'driver' => 'sqlite',
            'database' => ':memory:',
        ]);
        $name = $connection->writer()->getName();

        $reconnected = await $manager->reconnect($name);

        self::assertSame($connection, $reconnected);
    }

    public async function testReadWriteTypeIsProvidedInQueryExecutedEventAndQueryLog(
    ): Awaitable<void> {
        list($readPath, $writePath) = self::paths();
        $manager = self::manager(dict[
            'sqlite' => dict[
                'driver' => 'sqlite',
                'read' => dict['database' => $readPath],
                'write' => dict['database' => $writePath],
            ],
        ]);

        try {
            \touch($readPath);
            \touch($writePath);

            $connection = await $manager->connectUsing(
                'sqlite',
                dict[
                    'driver' => 'sqlite',
                    'read' => dict['database' => $readPath],
                    'write' => dict['database' => $writePath],
                ],
            );
            $writer = $connection->writer();
            $reader = $connection->reader() as nonnull;
            $events = self::listen(vec[$writer, $reader]);
            $writer->enableQueryLog();
            $reader->enableQueryLog();

            await $connection->execute(Sql::raw('select 1'));
            self::assertSame('write', self::shift($events));

            await $connection->select(Sql::raw('select 1'));
            self::assertSame('read', self::shift($events));

            await $connection->execute(Sql::raw('select 1'));
            self::assertSame('write', self::shift($events));

            await $connection->select(Sql::raw('select 1'));
            self::assertSame('read', self::shift($events));

            self::assertEmpty($events->value);
            self::assertSame(
                vec[
                    shape('query' => 'select 1', 'readWriteType' => 'write'),
                    shape('query' => 'select 1', 'readWriteType' => 'write'),
                ],
                self::log($writer),
            );
            self::assertSame(
                vec[
                    shape('query' => 'select 1', 'readWriteType' => 'read'),
                    shape('query' => 'select 1', 'readWriteType' => 'read'),
                ],
                self::log($reader),
            );
        } finally {
            self::remove($readPath);
            self::remove($writePath);
        }
    }

    public async function testConnectionsWithoutReadWriteConfigurationAlwaysShowAsWrite(
    ): Awaitable<void> {
        list($_, $writePath) = self::paths();
        $manager = self::manager();

        try {
            \touch($writePath);

            $connection = await $manager->connectUsing(
                'sqlite',
                dict['driver' => 'sqlite', 'database' => $writePath],
            );
            $events = self::listen(vec[$connection->writer()]);

            await $connection->execute(Sql::raw('select 1'));
            self::assertSame('write', self::shift($events));

            await $connection->select(Sql::raw('select 1'));
            self::assertSame('write', self::shift($events));

            await $connection->execute(Sql::raw('select 1'));
            self::assertSame('write', self::shift($events));

            await $connection->select(Sql::raw('select 1'));
            self::assertSame('write', self::shift($events));
        } finally {
            self::remove($writePath);
        }
    }

    public async function testQueryExceptionsProviderReadWriteType(
    ): Awaitable<void> {
        list($readPath, $writePath) = self::paths();
        $manager = self::manager();

        try {
            \touch($readPath);
            \touch($writePath);

            $connection = await $manager->connectUsing(
                'sqlite',
                dict[
                    'driver' => 'sqlite',
                    'read' => dict['database' => $readPath],
                    'write' => dict['database' => $writePath],
                ],
            );

            $exception = await self::queryException(
                () ==> $connection->writer()->statement(Sql::raw('xxxx')),
            );
            self::assertSame('write', $exception->readWriteType);

            $exception = await self::queryException(
                () ==> ($connection->reader() as nonnull)
                    ->statement(Sql::raw('xxxx')),
            );
            self::assertSame('read', $exception->readWriteType);

            $exception = await self::queryException(
                () ==> ReadWriteConnection::read($connection, Sql::raw('xxxx')),
            );
            self::assertSame('read', $exception->readWriteType);

            $exception = await self::queryException(
                () ==> ReadWriteConnection::read(
                    $connection,
                    Sql::raw('xxxx'),
                    true,
                ),
            );
            self::assertSame('write', $exception->readWriteType);
        } finally {
            self::remove($writePath);
            self::remove($readPath);
        }
    }

    private static async function queryException(
        (function(): Awaitable<mixed>) $query,
    ): Awaitable<QueryException> {
        try {
            await $query();
        } catch (QueryException $exception) {
            return $exception;
        }
        self::fail('Expected a QueryException');
    }

    private static function remove(string $path): void {
        if (\file_exists($path)) \unlink($path);
    }

    private static function paths(): (string, string) {
        $dir = \sys_get_temp_dir().'/dbconn-'.\getmypid();
        return tuple($dir.'-read.sqlite', $dir.'-write.sqlite');
    }

    // The readWriteType of each QueryExecuted the connections fire.
    private static function listen(
        vec<Connection> $connections,
    ): Ref<vec<?string>> {
        $events = new Ref<vec<?string>>(vec[]);
        foreach ($connections as $connection)
            $connection->listen((QueryExecuted $event) ==> {
                $events->value[] = $event->readWriteType;
            });
        return $events;
    }

    private static function shift(Ref<vec<?string>> $events): ?string {
        $first = $events->value[0] ?? null;
        $events->value = Vec\drop($events->value, 1);
        return $first;
    }

    private static function log(
        Connection $connection,
    ): vec<shape('query' => string, 'readWriteType' => ?string)> {
        return Vec\map(
            $connection->getQueryLog(),
            $entry ==> shape(
                'query' => $entry['query'],
                'readWriteType' => $entry['readWriteType'],
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_connections_test(
): Awaitable<void> {
    await (new DatabaseConnectionsTest())->run();
}
