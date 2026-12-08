namespace Hacklar\Test\Laravel\Integration\Events;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Events\Dispatcher;

final class ListenerTestEvent {}

/**
 * Port of laravel/framework tests/Integration/Events/ListenerTest.php.
 *
 * The 'db.transactions' DatabaseTransactionsManager becomes the dispatcher's
 * transaction manager resolver over an in-memory SQLite connection, and
 * $manager->begin()/commit() is a transaction on that connection. A class
 * listener with $afterCommit = true is registered with listenAfterCommit(),
 * and the class listeners' static $ran flags are refs captured by the
 * listener closures.
 */
final class ListenerTest extends TestCase {
    public async function testClassListenerRunsImmediatelyInsideTransaction(
    ): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        $ran = new \HH\Lib\Ref(false);
        $events = new Dispatcher<ListenerTestEvent>();
        $events->setTransactionManagerResolver(
            () ==> $db->currentTransaction(),
        );
        $events->listen(async $_ ==> {
            $ran->value = true;
        });

        await $db->transaction(async $_tx ==> {
            await $events->dispatch(new ListenerTestEvent());

            self::assertTrue($ran->value);
        });
        await $db->close();
    }

    public async function testClassListenerRunsNormallyIfNoTransactions(
    ): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        $ran = new \HH\Lib\Ref(false);
        $events = new Dispatcher<ListenerTestEvent>();
        $events->setTransactionManagerResolver(
            () ==> $db->currentTransaction(),
        );
        $events->listen(async $_ ==> {
            $ran->value = true;
        });

        await $events->dispatch(new ListenerTestEvent());

        self::assertTrue($ran->value);
        await $db->close();
    }

    public async function testClassListenerDoesntRunInsideTransaction(
    ): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        $ran = new \HH\Lib\Ref(false);
        $events = new Dispatcher<ListenerTestEvent>();
        $events->setTransactionManagerResolver(
            () ==> $db->currentTransaction(),
        );
        $events->listenAfterCommit(async $_ ==> {
            $ran->value = true;
        });

        await $db->transaction(async $_tx ==> {
            await $events->dispatch(new ListenerTestEvent());

            self::assertFalse($ran->value);
        });

        self::assertTrue($ran->value);
        await $db->close();
    }
}

<<__EntryPoint>>
async function laravel_integration_events_listener_test(): Awaitable<void> {
    await (new ListenerTest())->run();
}
