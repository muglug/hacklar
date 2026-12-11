namespace Hacklar\Test\Laravel\Integration\Session;

use type Hacklar\{Clock, Executor, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Request;
use type Illuminate\Session\DatabaseSessionHandler;

/**
 * Port of laravel/framework tests/Integration/Session/DatabaseSessionHandlerTest.php.
 *
 * Hack differences: the table is created with raw SQL on an in-memory
 * SQLite connection; Carbon's test clock is a Hacklar\Clock given to the
 * handler. Laravel's container, which supplies the request and user, is
 * forRequest() plus the recordMetadata flag; clone stays clone. The PHP
 * SessionHandlerInterface open()/close() return true here too.
 */
final class DatabaseSessionHandlerTest extends TestCase {
    public async function test_basic_read_write_functionality(
    ): Awaitable<void> {
        $connection = await self::connection();
        $clock = new Clock('UTC', 1700000000);
        $handler = (
            new DatabaseSessionHandler(
                $connection,
                'sessions',
                1,
                true,
                null,
                $clock,
            )
        )->forRequest(self::request());

        self::assertSame('', await $handler->read('invalid_session_id'));

        self::assertTrue($handler->open('', ''));
        self::assertTrue($handler->close());

        self::assertTrue(
            await $handler->write('valid_session_id_2425', '{"foo":"bar"}'),
        );
        self::assertSame(
            '{"foo":"bar"}',
            await $handler->read('valid_session_id_2425'),
        );
        self::assertSame(1, await self::count($connection));
        $session = await self::first($connection);
        self::assertNotNull($session['user_agent'] ?? null);
        self::assertNotNull($session['ip_address'] ?? null);

        self::assertTrue(
            await $handler->write('valid_session_id_2425', '{"over":"ride"}'),
        );
        self::assertSame(
            '{"over":"ride"}',
            await $handler->read('valid_session_id_2425'),
        );
        self::assertSame(1, await self::count($connection));

        self::assertTrue(await $handler->write('other_id', 'data'));
        self::assertSame(1, await self::count($connection));

        $handler->setExists(false);
        self::assertTrue(await $handler->write('other_id', 'data'));
        self::assertSame(2, await self::count($connection));

        $clock->setTestNow(new \DateTimeImmutable('@'.(1700000000 + 120)));
        self::assertSame('', await $handler->read('valid_session_id_2425'));

        self::assertTrue(
            await $handler->write('valid_session_id_2425', '{"come":"alive"}'),
        );
        self::assertSame(
            '{"come":"alive"}',
            await $handler->read('valid_session_id_2425'),
        );
    }

    public async function test_garbage_collector(): Awaitable<void> {
        $connection = await self::connection();
        $clock = new Clock('UTC', 1700000000);
        $handler = new DatabaseSessionHandler(
            $connection,
            'sessions',
            1,
            true,
            null,
            $clock,
        );
        await $handler->write('simple_id_1', 'abcd');
        self::assertSame(0, await $handler->gc(1));

        $clock->setTestNow(new \DateTimeImmutable('@'.(1700000000 + 2)));
        $handler = new DatabaseSessionHandler(
            $connection,
            'sessions',
            1,
            true,
            null,
            $clock,
        );
        await $handler->write('simple_id_2', 'abcd');
        self::assertSame(1, await $handler->gc(2));
        self::assertSame(1, await self::count($connection));

        $clock->setTestNow(new \DateTimeImmutable('@'.(1700000000 + 4)));
        self::assertSame(1, await $handler->gc(1));
        self::assertSame(0, await self::count($connection));
    }

    public async function test_destroy(): Awaitable<void> {
        $connection = await self::connection();
        $handler1 =
            new DatabaseSessionHandler($connection, 'sessions', 1, true);
        $handler2 = clone $handler1;
        await $handler1->write('id_1', 'some data');
        await $handler2->write('id_2', 'some data');

        self::assertTrue(await $handler1->destroy('invalid_session_id'));
        self::assertSame(2, await self::count($connection));

        self::assertTrue(await $handler2->destroy('id_1'));
        self::assertSame(1, await self::count($connection, 'id_2'));
    }

    public async function test_it_can_work_without_container(
    ): Awaitable<void> {
        $connection = await self::connection();
        $handler = new DatabaseSessionHandler($connection, 'sessions', 1);

        self::assertTrue(await $handler->write('session_id', 'some data'));
        self::assertSame('some data', await $handler->read('session_id'));
        self::assertSame(1, await self::count($connection));
        $session = await self::first($connection);
        self::assertNull($session['user_agent'] ?? null);
        self::assertNull($session['ip_address'] ?? null);
        self::assertNull($session['user_id'] ?? null);
    }

    private static function request(): Request {
        $request = new Request(
            'GET',
            '/',
            '',
            dict['User-Agent' => 'Symfony'],
            dict[],
            dict[],
            '127.0.0.1',
        );
        return $request;
    }

    private static async function connection(): Awaitable<Executor> {
        $connection =
            await \Illuminate\Database\Connectors\SQLiteConnector::open(
                ':memory:',
            );
        await $connection->execute(Sql::raw(
            'CREATE TABLE sessions (id VARCHAR(255) PRIMARY KEY, user_id VARCHAR(255), ip_address VARCHAR(45), user_agent TEXT, payload TEXT NOT NULL, last_activity BIGINT NOT NULL)',
        ));
        return $connection;
    }

    private static async function count(
        Executor $connection,
        ?string $id = null,
    ): Awaitable<int> {
        $sql = Sql::raw('SELECT COUNT(*) AS c FROM sessions');
        if ($id is nonnull)
            $sql = $sql->then(Sql::raw(' WHERE id = '))->then(Sql::value($id));
        $rows = (await $connection->execute($sql))['rows'];
        return (int)($rows[0]['c'] ?? 0);
    }

    private static async function first(
        Executor $connection,
    ): Awaitable<dict<string, mixed>> {
        $rows = (
            await $connection->execute(
                Sql::raw('SELECT * FROM sessions LIMIT 1'),
            )
        )['rows'];
        return $rows[0] ?? dict[];
    }
}

<<__EntryPoint>>
async function laravel_integration_session_database_session_handler_test(
): Awaitable<void> {
    await (new DatabaseSessionHandlerTest())->run();
}
