namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{Connection, ConnectionDispatchedEvent};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Events\{
    QueryExecuted,
    StatementPrepared,
    TransactionBeginning,
    TransactionCommitted,
    TransactionCommitting,
    TransactionRolledBack,
};
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of the event cases of laravel/framework
 * tests/Database/DatabaseConnectionTest.php.
 *
 * Transactions run through transaction() with a callback, as the
 * connection has no beginTransaction(), commit() or rollBack(), and the
 * tests use a real in-memory database instead of a PDO stub. Queries are
 * dispatched by execution, as there is no public logQuery().
 *
 * Left out: the rest of DatabaseConnectionTest, which covers PDO handling,
 * the query grammar and pretend-mode internals that this connection does
 * not share with Laravel's (see docs/database.md).
 */
final class DatabaseConnectionTest extends TestCase {
    private static async function connection(
    ): Awaitable<(Connection, EventFake<ConnectionDispatchedEvent>)> {
        $connection = await SQLiteConnector::connect(':memory:');
        $connection->setName('name');
        $events = new EventFake<ConnectionDispatchedEvent>();
        $connection->setEventDispatcher($events);
        return tuple($connection, $events);
    }

    public async function testBeganTransactionFiresEventsIfSet(
    ): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {});
        $events->assertDispatched<TransactionBeginning>(
            $event ==> $event->connectionName === 'name',
        );
    }

    public async function testCommittedFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {});
        $events->assertDispatched<TransactionCommitted>();
    }

    public async function testCommittingFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {});
        $events->assertDispatched<TransactionCommitting>();
        $events->assertDispatched<TransactionCommitted>();
    }

    public async function testRollBackedFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $connection->transaction(async $_ ==> {
                throw new \RuntimeException('rolled back');
            }),
        );
        $events->assertDispatched<TransactionRolledBack>();
        $events->assertNotDispatched<TransactionCommitted>();
    }

    // Added: a nested transaction is a savepoint with its own events.
    public async function testNestedTransactionsFireEvents(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {
            await $connection->transaction(async $_ ==> {});
        });
        $events->assertDispatchedTimes<TransactionBeginning>(2);
        $events->assertDispatchedTimes<TransactionCommitted>(2);
        $events->assertDispatchedTimes<TransactionCommitting>(1);
    }

    public async function testLogQueryFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->select(
            Sql::raw('SELECT ')->then(Sql::value('foo'))
                ->then(Sql::raw(' AS foo')),
        );
        $events->assertDispatched<QueryExecuted>(
            $event ==> $event->connectionName === 'name' &&
                $event->bindings === vec['foo'] &&
                $event->time is float &&
                $event->toRawSql() === "SELECT 'foo' AS foo",
        );
        $events->assertDispatched<StatementPrepared>();
    }
}

<<__EntryPoint>>
async function database_connection_test(): Awaitable<void> {
    await (new DatabaseConnectionTest())->run();
}
