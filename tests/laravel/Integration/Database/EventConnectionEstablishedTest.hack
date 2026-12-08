namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\ConnectionDispatchedEvent;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Events\ConnectionEstablished;
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework
 * tests/Integration/Database/EventConnectionEstablishedTest.php.
 *
 * Laravel dispatches ConnectionEstablished when migrate:fresh reconnects;
 * here connections are opened by the connectors, which dispatch it to the
 * dispatcher they are given, so the test opens a connection.
 */
final class EventConnectionEstablishedTest extends TestCase {
    public async function testItListenToEstablishedConnectionOnReconnect(
    ): Awaitable<void> {
        $events = new EventFake<ConnectionDispatchedEvent>();

        $events->assertNotDispatched<ConnectionEstablished>();

        $connection =
            await SQLiteConnector::connect(':memory:', 'hhvm', $events);

        $events->assertDispatched<ConnectionEstablished>(
            $event ==> $event->connection === $connection,
        );
        self::assertSame($events, $connection->getEventDispatcher());
    }
}

<<__EntryPoint>>
async function event_connection_established_test(): Awaitable<void> {
    await (new EventConnectionEstablishedTest())->run();
}
