namespace Hacklar\Test\Laravel\Redis;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Redis\Connections\{Connection, RedisCommandEvent};
use type Illuminate\Redis\Events\{CommandExecuted, CommandFailed};

/**
 * Port of laravel/framework tests/Redis/RedisEventsTest.php.
 *
 * The phpredis client double that throws becomes a connection to a closed
 * local port, so the command fails while connecting; the EventFake is a
 * typed dispatcher whose listener records each event. Commands take one
 * vec, so command('get', ['key']) is command(vec['GET', 'key']).
 */
final class RedisEventsTest extends TestCase {
    private vec<RedisCommandEvent> $dispatched = vec[];

    private function connection(): Connection {
        $this->dispatched = vec[];
        $events = new Dispatcher<RedisCommandEvent>();
        $events->listen(async $event ==> {
            $this->dispatched[] = $event;
            return null;
        });
        $connection = new Connection(
            '127.0.0.1',
            1,
            '',
            '',
            0,
            '',
            null,
            1000000000,
            1000000000,
        );
        $connection->setEventDispatcher($events);
        return $connection;
    }

    private async function failCommand(
        Connection $connection,
    ): Awaitable<void> {
        try {
            await $connection->command(vec['GET', 'key']);
        } catch (\Exception $_) {
            // Expected exception.
        }
    }

    public async function testCommandFailedEventIsDispatched(
    ): Awaitable<void> {
        $connection = $this->connection();
        await $this->failCommand($connection);
        $failed = Vec\filter($this->dispatched, $e ==> $e is CommandFailed);
        self::assertCount(1, $failed);
        $event = $failed[0] as CommandFailed;
        self::assertSame('GET', $event->command);
        self::assertSame(vec['key'], $event->parameters);
        self::assertTrue($event->exception is \Exception);
    }

    public async function testCommandExecutedEventIsNotDispatchedWhenCommandFails(
    ): Awaitable<void> {
        $connection = $this->connection();
        await $this->failCommand($connection);
        self::assertCount(
            1,
            Vec\filter($this->dispatched, $e ==> $e is CommandFailed),
        );
        self::assertFalse(
            C\any($this->dispatched, $e ==> $e is CommandExecuted),
        );
    }

    public async function testCommandFailedEventContainsConnectionName(
    ): Awaitable<void> {
        $connection = $this->connection();
        $connection->setName('test-connection');
        await $this->failCommand($connection);
        $event = C\firstx($this->dispatched) as CommandFailed;
        self::assertSame('test-connection', $event->connectionName);
    }

    public function testListenForFailuresRegistersCallback(): void {
        $events = new Dispatcher<RedisCommandEvent>();
        $connection = new Connection('127.0.0.1', 1, '', '', 0, '');
        $connection->setEventDispatcher($events);
        $connection->listenForFailures(async $_event ==> {});
        self::assertTrue($events->hasListeners());
    }
}

<<__EntryPoint>>
async function laravel_redis_redis_events_test(): Awaitable<void> {
    await (new RedisEventsTest())->run();
}
