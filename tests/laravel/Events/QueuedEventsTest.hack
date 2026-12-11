namespace Hacklar\Test\Laravel\Events;

use namespace Hacklar;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Testing\Fakes\QueueFake;

/**
 * Port of laravel/framework tests/Events/QueuedEventsTest.php.
 *
 * Laravel queues class-based ShouldQueue listeners and reads their queue
 * options from methods, properties and attributes. Hack cannot serialize
 * a closure or resolve a listener class from a string, so a queued
 * listener is registered with listenQueued(): a job name, an event codec,
 * the listener, a delay and typed options. The listener runs on the
 * JobQueue it is registered with, so that queue's name stands in for
 * viaQueue(). A QueueFake on a JobQueue over in-memory SQLite stands in
 * for Laravel's QueueFake and queue doubles; the middleware case runs the
 * job through a synchronous JobQueue.
 *
 * Left out, as they read options from listener classes (methods,
 * properties or attributes) that a closure listener does not have:
 * testQueueIsSetByGetQueue, testQueueIsSetByGetConnection,
 * testQueueIsSetByGetQueueDynamically,
 * testQueueIsSetByGetConnectionDynamically, testQueueIsSetUsingQueueRoutes,
 * testConnectionIsSetUsingForwardedQueue,
 * testDelayIsSetByWithDelayDynamically,
 * testQueuePropagateRetryUntilAndMaxExceptions,
 * testQueuePropagatesCountCrashesAsExceptions, testQueuePropagateTries,
 * testQueuePropagateMessageGroupProperty,
 * testQueuePropagateMessageGroupMethodOverProperty,
 * testQueuePropagateDeduplicationIdMethod,
 * testQueuePropagateDeduplicatorMethodOverDeduplicationIdMethod,
 * testDispatchesOnQueueDefinedWithEnum, the ShouldBeUnique cases
 * (testQueuePropagatesShouldBeUnique through
 * testUniqueUntilProcessingLockIsReleasedBeforeHandling),
 * testExplicitListenerDelayTakesPrecedenceOverDebounceDelay (the debounce
 * interval is the listener's delay), testDebouncedListenerMaxWaitForcesImmediateExecution
 * and testDebounceViaUsesListenerCacheRepository (debounce state lives in
 * the queue's database tables, not a cache repository), and
 * testDebouncedListenerCannotAlsoBeUnique.
 *
 * Left out by name:
 * - Unique queued listeners (ShouldBeUnique listener classes,
 *   uniqueId()/uniqueVia() and their locks) are not ported:
 *   testUniqueListenerNotQueuedWhenLockNotAcquired,
 *   testQueuePropagatesShouldBeUniqueUntilProcessing,
 *   testQueuePropagatesUniqueIdFromMethod,
 *   testUniqueLockKeyUsesListenerClassName,
 *   testUniqueLockIsAcquiredWithListenerClassName,
 *   testUniqueViaUsesListenerCacheRepository,
 *   testUniqueLockIsReleasedOnProcessingWithListenerClassName.
 */
final class QueuedEventsTest extends TestCase {
    public async function testQueuedEventHandlersAreQueued(): Awaitable<void> {
        $db = await self::database();
        $jobs = new Hacklar\JobQueue($db);
        $fakeQueue = new QueueFake($jobs);
        $d = new Dispatcher<QueuedTestEvent>();

        self::listenQueued($d, $jobs);
        await $d->dispatch(new QueuedTestEvent('foo'));

        $fakeQueue->assertPushedOn('default', 'event.some.event');
    }

    public async function testCustomizedQueuedEventHandlersAreQueued(
    ): Awaitable<void> {
        $db = await self::database();
        $jobs = new Hacklar\JobQueue($db, null, null, null, 'my_queue');
        $fakeQueue = new QueueFake($jobs);
        $d = new Dispatcher<QueuedTestEvent>();

        self::listenQueued($d, $jobs);
        await $d->dispatch(new QueuedTestEvent('foo'));

        $fakeQueue->assertPushedOn('my_queue', 'event.some.event');
    }

    public async function testDelayIsSetByWithDelay(): Awaitable<void> {
        $db = await self::database();
        $jobs = new Hacklar\JobQueue($db);
        $fakeQueue = new QueueFake($jobs);
        $d = new Dispatcher<QueuedTestEvent>();

        self::listenQueued($d, $jobs, 20);
        await $d->dispatch(new QueuedTestEvent('foo'));

        $pushed = $fakeQueue->jobs('event.some.event');
        self::assertCount(1, $pushed);
        self::assertSame(20, $pushed[0]['delay']);
        self::assertSame('foo', $pushed[0]['payload']);
    }

    public async function testQueuePropagateMiddleware(): Awaitable<void> {
        $db = await self::database();
        $jobs =
            new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
        $trace = new Ref(vec[]);
        $d = new Dispatcher<QueuedTestEvent>();

        $d->listenQueued(
            $jobs,
            'some.event',
            $event ==> $event->value,
            $payload ==> new QueuedTestEvent($payload),
            async $event ==> {
                $trace->value[] = 'handle '.$event->value;
            },
            0,
            shape(
                'middleware' => vec[
                    async ($payload, $next) ==> {
                        $trace->value[] = 'middleware '.$payload;
                        await $next($payload);
                    },
                ],
            ),
        );
        await $d->dispatch(new QueuedTestEvent('foo'));

        self::assertSame(vec['middleware foo', 'handle foo'], $trace->value);
    }

    public async function testQueuePropagatesDebounceOptions(
    ): Awaitable<void> {
        $db = await self::database();
        $jobs = new Hacklar\JobQueue($db);
        $fakeQueue = new QueueFake($jobs);
        $d = new Dispatcher<QueuedTestEvent>();

        self::listenQueued(
            $d,
            $jobs,
            30,
            shape('debounce' => (QueuedTestEvent $event) ==> $event->value),
        );
        await $d->dispatch(new QueuedTestEvent('event-123'));

        $pushed = $fakeQueue->jobs('event.some.event');
        self::assertCount(1, $pushed);
        self::assertSame(30, $pushed[0]['delay']);
    }

    private static function listenQueued(
        Dispatcher<QueuedTestEvent> $d,
        Hacklar\JobQueue $jobs,
        int $delay = 0,
        Hacklar\QueuedListenerOptions<QueuedTestEvent> $options = shape(),
    ): void {
        $d->listenQueued(
            $jobs,
            'some.event',
            $event ==> $event->value,
            $payload ==> new QueuedTestEvent($payload),
            async $_event ==> {},
            $delay,
            $options,
        );
    }

    private static function database(
    ): Awaitable<\Illuminate\Database\Connection> {
        return
            \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    }
}

final class QueuedTestEvent {
    public function __construct(public string $value) {}
}

<<__EntryPoint>>
async function laravel_events_queued_events_test(): Awaitable<void> {
    await (new QueuedEventsTest())->run();
}
