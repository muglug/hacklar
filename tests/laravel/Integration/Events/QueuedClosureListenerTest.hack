namespace Hacklar\Test\Laravel\Integration\Events;

use namespace Hacklar;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Testing\Fakes\QueueFake;
use function Illuminate\Events\queueable;

/**
 * Port of laravel/framework tests/Integration/Events/QueuedClosureListenerTest.php.
 *
 * Hack closures cannot be serialized, so queueable() takes a job name and
 * an event codec, and resolve() registers the closure's job on a JobQueue
 * (see Illuminate\Events\QueuedClosure). A QueueFake over a JobQueue on
 * in-memory SQLite stands in for Bus::fake(): the queued job is the
 * closure's job name rather than a CallQueuedListener for
 * InvokeQueuedClosure. The message group and deduplicator cases check the
 * options kept on the QueuedClosure, as the queue has no FIFO groups.
 * Added: the job runs the closure on a synchronous queue, and a failing
 * closure runs its catch callbacks.
 */
final class QueuedClosureListenerTest extends TestCase {
    public async function testAnonymousQueuedListenerIsQueued(
    ): Awaitable<void> {
        $jobs = new Hacklar\JobQueue(await self::database());
        $fake = new QueueFake($jobs);
        $events = new Dispatcher<TestEvent>();
        $events->listen(
            self::listener()
                ->catch(async ($_event, $_e) ==> {})
                ->onConnection(null)
                ->onQueue(null)
                ->resolve($jobs),
        );

        await $events->dispatch(new TestEvent('payload'));

        $fake->assertPushed('event.closure.test');
        self::assertSame(
            'payload',
            $fake->jobs('event.closure.test')[0]['payload'],
        );
    }

    public function testAnonymousQueuedListenerIsQueuedOnMessageGroup(): void {
        $listener = self::listener()
            ->catch(async ($_event, $_e) ==> {})
            ->onConnection(null)
            ->onQueue(null)
            ->onGroup('group-1');
        self::assertSame('group-1', $listener->messageGroup);
    }

    public function testAnonymousQueuedListenerIsQueuedWithDeduplicator(
    ): void {
        $listener = self::listener()
            ->catch(async ($_event, $_e) ==> {})
            ->onConnection(null)
            ->onQueue(null)
            ->withDeduplicator($_event ==> 'deduplicator-1');
        $deduplicator = $listener->deduplicator as nonnull;
        self::assertSame('deduplicator-1', $deduplicator(new TestEvent('')));
    }

    public async function testDelayIsUsedWhenQueued(): Awaitable<void> {
        $jobs = new Hacklar\JobQueue(await self::database());
        $fake = new QueueFake($jobs);
        $events = new Dispatcher<TestEvent>();
        $events->listen(self::listener()->delay(15)->resolve($jobs));

        await $events->dispatch(new TestEvent('later'));

        self::assertSame(15, $fake->jobs('event.closure.test')[0]['delay']);
    }

    public async function testQueuedClosureRunsOnTheWorker(): Awaitable<void> {
        $jobs = new Hacklar\JobQueue(
            await self::database(),
            null,
            null,
            Hacklar\ImmediateQueue::SYNC,
        );
        $handled = new Ref(vec[]);
        $events = new Dispatcher<TestEvent>();
        $events->listen(
            queueable<TestEvent>(
                'test',
                async $event ==> {
                    $handled->value[] = $event->value;
                },
                $event ==> $event->value,
                $payload ==> new TestEvent($payload),
            )->resolve($jobs),
        );

        await $events->dispatch(new TestEvent('ran'));

        self::assertSame(vec['ran'], $handled->value);
    }

    public async function testCatchCallbacksRunWhenTheClosureFails(
    ): Awaitable<void> {
        $jobs = new Hacklar\JobQueue(
            await self::database(),
            null,
            null,
            Hacklar\ImmediateQueue::SYNC,
        );
        $caught = new Ref(vec[]);
        $events = new Dispatcher<TestEvent>();
        $events->listen(
            queueable<TestEvent>(
                'failing',
                async $_event ==> {
                    throw new \RuntimeException('closure failed');
                },
                $event ==> $event->value,
                $payload ==> new TestEvent($payload),
            )
                ->catch(async ($event, $e) ==> {
                    $caught->value[] = $event->value.': '.$e->getMessage();
                })
                ->resolve($jobs),
        );

        try {
            await $events->dispatch(new TestEvent('boom'));
        } catch (\Throwable $_) {
        }

        self::assertSame(vec['boom: closure failed'], $caught->value);
    }

    private static function listener(
    ): \Illuminate\Events\QueuedClosure<TestEvent> {
        return queueable<TestEvent>(
            'test',
            async $_event ==> {},
            $event ==> $event->value,
            $payload ==> new TestEvent($payload),
        );
    }

    private static function database(
    ): Awaitable<\Illuminate\Database\Connection> {
        return \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
    }
}

final class TestEvent {
    public function __construct(public string $value) {}
}

<<__EntryPoint>>
async function laravel_integration_events_queued_closure_listener_test(
): Awaitable<void> {
    await (new QueuedClosureListenerTest())->run();
}
