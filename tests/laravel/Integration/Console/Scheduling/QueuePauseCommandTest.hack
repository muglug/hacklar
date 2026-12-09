namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\{C, IO, Str};
use type Hacklar\{Clock, QueuePauseState, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{QueueManager, QueuePauseEvent, Worker};
use type Illuminate\Queue\Console\{PauseCommand, ResumeCommand};
use type Illuminate\Queue\Events\{QueuePaused, QueuesPaused, QueuesResumed};

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/QueuePauseCommandTest.php.
 *
 * The queue manager keeps pause state in a Hacklar\QueuePauseState over an
 * in-memory SQLite database, and Event::fake() is a listener on the typed
 * pause-event dispatcher given to usePauseState(). artisan() runs
 * queue:pause and queue:resume through a console Application. Nothing is
 * left out.
 */
final class QueuePauseCommandTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Worker::$pausable = true;
    }

    public async function testDispatchesEvent(): Awaitable<void> {
        list($console, $events) = await self::console();

        await self::artisan($console, 'queue:pause default');

        self::assertTrue(C\any($events->value, $e ==> $e is QueuePaused));
    }

    public async function testPauseAllDispatchesEvent(): Awaitable<void> {
        list($console, $events) = await self::console();

        await self::artisan($console, 'queue:pause --all');

        self::assertTrue(C\any($events->value, $e ==> $e is QueuesPaused));
    }

    public async function testResumeAllDispatchesEvent(): Awaitable<void> {
        list($console, $events) = await self::console();

        await self::artisan($console, 'queue:resume --all');

        self::assertTrue(C\any($events->value, $e ==> $e is QueuesResumed));
    }

    public async function testDisabledError(): Awaitable<void> {
        list($console, $events) = await self::console();

        Worker::$pausable = false;

        self::assertSame(
            1,
            await self::artisan($console, 'queue:pause default'),
        );

        self::assertFalse(C\any($events->value, $e ==> $e is QueuePaused));
    }

    private static async function console(
    ): Awaitable<(Artisan, Ref<vec<QueuePauseEvent>>)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_features (id CHAR(64) PRIMARY KEY, enabled INTEGER NOT NULL, contents TEXT)',
        ));
        $events = new Dispatcher<QueuePauseEvent>();
        $observed = new Ref<vec<QueuePauseEvent>>(vec[]);
        $events->listen(async $event ==> {
            $observed->value[] = $event;
        });
        $manager = (new QueueManager('database'))->usePauseState(
            new QueuePauseState($db, new Clock('UTC', 1700000000)),
            $events,
        );
        $console = new Artisan();
        (new PauseCommand($manager))->register($console);
        (new ResumeCommand($manager))->register($console);
        return tuple($console, $observed);
    }

    private static function artisan(
        Artisan $console,
        string $command,
    ): Awaitable<int> {
        return $console->run(
            Str\split($command, ' '),
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                false,
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_queue_pause_command_test(
): Awaitable<void> {
    await (new QueuePauseCommandTest())->run();
}
