namespace Hacklar\Test\Laravel\Bus;

use type Hacklar\{JobQueue, QueuedCommand};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Database\Connection;
use type Illuminate\Queue\QueueRoutes;

/**
 * Port of laravel/framework tests/Bus/BusDispatcherTest.php.
 *
 * Commands are bus commands (Hacklar\QueuedCommand) or closures. The
 * dispatcher's queue resolver records the connection and queue it is asked
 * for and opens that queue on a database queue over an in-memory SQLite
 * database, so where Laravel asserts on a QueueFake or a mocked queue's
 * push/later/bulk, the port checks the resolved routes and the queued
 * jobs' sizes on each queue. Queue routes match a command's job name,
 * where Laravel matches its class. A forwarded queue is resolved by the
 * dispatcher (testCommandsAreForwardedToConnectionByQueueName opens
 * "processing" on "cloud"), where Laravel's QueueFake records the job's
 * own queue name.
 *
 * Left out: testCommandsThatShouldQueueIsQueuedUsingCustomHandler (a
 * command's queue() method choosing how it is pushed; a bus command has no
 * methods to override), testCommandsAreQueuedUsingAttributesInheritedFromParentClass
 * (queue attributes read from the command's class hierarchy),
 * testDispatcherCanDispatchStandAloneHandler (map() of command classes to
 * handler classes: a Hack command is its own closure or a named job).
 *
 * testPipeThroughWrapsCommandsRunInProcess is a Hack addition for
 * pipeThrough(), whose pipes are HackCompat\Bus\CommandPipe objects.
 */
final class BusDispatcherTest extends TestCase {
    const string QUEUEABLE = 'BusDispatcherQueueable';
    const string SPECIFIC_QUEUE = 'BusDispatcherTestSpecificQueueCommand';

    private vec<(?string, ?string)> $routes = vec[];

    public async function testCommandsThatShouldQueueIsQueued(
    ): Awaitable<void> {
        list($dispatcher, $queue, $db) = await $this->dispatcher();

        await $dispatcher->dispatch(self::command(self::QUEUEABLE));

        self::assertSame(1, await $queue->size());
        await $db->close();
    }

    public async function testCommandsThatShouldQueueIsQueuedUsingCustomQueueAndDelay(
    ): Awaitable<void> {
        list($dispatcher, $queue, $db) = await $this->dispatcher();

        $command =
            self::command('BusDispatcherTestSpecificQueueAndDelayCommand')
                ->onQueue('foo');
        $command->delay(10);
        await $dispatcher->dispatch($command);

        self::assertEquals(vec[tuple(null, 'foo')], $this->routes);
        $foo = $queue->forRoute('database', 'foo');
        self::assertSame(1, await $foo->delayedSize());
        self::assertSame(0, await $queue->size());
        await $db->close();
    }

    public async function testCommandsAreDispatchedWithQueueRoute(
    ): Awaitable<void> {
        $routes = new QueueRoutes();
        $routes->set(self::QUEUEABLE, 'high-priority');
        list($dispatcher, $queue, $db) = await $this->dispatcher($routes);

        await $dispatcher->dispatch(self::command(self::QUEUEABLE));

        self::assertEquals(vec[tuple(null, 'high-priority')], $this->routes);
        self::assertSame(
            1,
            await $queue->forRoute('database', 'high-priority')->size(),
        );
        await $db->close();
    }

    public async function testCommandsAreForwardedToConnectionByQueueName(
    ): Awaitable<void> {
        $routes = new QueueRoutes();
        $routes->forward('reports', 'processing', 'cloud');
        list($dispatcher, $queue, $db) = await $this->dispatcher($routes);

        await $dispatcher->dispatch(
            self::command(self::QUEUEABLE)->onQueue('reports'),
        );

        self::assertEquals(vec[tuple('cloud', 'processing')], $this->routes);
        self::assertSame(
            1,
            await $queue->forRoute('database', 'processing')->size(),
        );
        await $db->close();
    }

    public async function testExplicitConnectionWinsOverForwardedQueue(
    ): Awaitable<void> {
        $routes = new QueueRoutes();
        $routes->forward('reports', 'processing', 'cloud');
        list($dispatcher, $queue, $db) = await $this->dispatcher($routes);

        await $dispatcher->dispatch(
            self::command(self::QUEUEABLE)
                ->onConnection('redis')
                ->onQueue('reports'),
        );

        self::assertEquals(vec[tuple('redis', 'reports')], $this->routes);
        self::assertSame(
            1,
            await $queue->forRoute('database', 'reports')->size(),
        );
        await $db->close();
    }

    public async function testDispatchNowShouldNeverQueue(): Awaitable<void> {
        list($dispatcher, $queue, $db) = await $this->dispatcher();

        $result = await $dispatcher->dispatch(async () ==> 'handled');

        self::assertSame('handled', $result['result'] ?? null);
        self::assertEquals(vec[], $this->routes);
        self::assertSame(0, await $queue->size());
        await $db->close();
    }

    public async function testPipeThroughWrapsCommandsRunInProcess(
    ): Awaitable<void> {
        $dispatcher = new Dispatcher();
        $log = new \HH\Lib\Ref(vec<string>[]);
        $dispatcher->pipeThrough(vec[
            new BusDispatcherTestPipe('outer', $log),
            new BusDispatcherTestPipe('inner', $log),
        ]);

        $result = await $dispatcher->dispatchNow(async () ==> {
            $log->value[] = 'command';
            return 'handled';
        });

        self::assertSame('handled', $result);
        self::assertSame(
            vec['outer', 'inner', 'command', 'inner done', 'outer done'],
            $log->value,
        );
    }

    public async function testOnConnectionOnJobWhenDispatching(
    ): Awaitable<void> {
        list($dispatcher, $queue, $db) = await $this->dispatcher();

        await $dispatcher->dispatch(
            self::command('ShouldNotBeDispatched')->onConnection('null'),
        );

        self::assertEquals(vec[tuple('null', null)], $this->routes);
        self::assertSame(1, await $queue->size());
        await $db->close();
    }

    public async function testDispatchBulk(): Awaitable<void> {
        list($dispatcher, $queue, $db) = await $this->dispatcher();

        await $dispatcher->bulk(vec[
            self::command(self::QUEUEABLE),
            self::command(self::QUEUEABLE),
            self::command(self::SPECIFIC_QUEUE)->onQueue('high'),
        ]);

        self::assertEquals(
            vec[tuple(null, null), tuple(null, 'high')],
            $this->routes,
        );
        self::assertSame(2, await $queue->size());
        self::assertSame(1, await $queue->forRoute('database', 'high')->size());
        await $db->close();
    }

    // A dispatcher whose resolver records each route and opens its queue
    // on the database queue.
    private async function dispatcher(
        ?QueueRoutes $routes = null,
    ): Awaitable<(Dispatcher, JobQueue, Connection)> {
        $this->routes = vec[];
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        $queue = new JobQueue($db);
        foreach (
            vec[
                self::QUEUEABLE,
                self::SPECIFIC_QUEUE,
                'BusDispatcherTestSpecificQueueAndDelayCommand',
                'ShouldNotBeDispatched',
            ] as $name
        ) {
            $queue->register($name, async $_ ==> {});
        }
        $dispatcher = new Dispatcher(
            (?string $connection, ?string $lane) ==> {
                $this->routes[] = tuple($connection, $lane);
                return $lane is null
                    ? $queue
                    : $queue->forRoute('database', $lane);
            },
            $routes,
        );
        return tuple($dispatcher, $queue, $db);
    }

    private static function command(string $name): QueuedCommand {
        return new QueuedCommand(shape('name' => $name, 'payload' => ''));
    }
}

final class BusDispatcherTestPipe implements \HackCompat\Bus\CommandPipe {
    public function __construct(
        private string $name,
        private \HH\Lib\Ref<vec<string>> $log,
    ) {}

    public async function handle<T>(
        (function(): Awaitable<T>) $command,
        (function((function(): Awaitable<T>)): Awaitable<T>) $next,
    ): Awaitable<T> {
        $this->log->value[] = $this->name;
        $result = await $next($command);
        $this->log->value[] = $this->name.' done';
        return $result;
    }
}

<<__EntryPoint>>
async function laravel_bus_dispatcher_test(): Awaitable<void> {
    await (new BusDispatcherTest())->run();
}
