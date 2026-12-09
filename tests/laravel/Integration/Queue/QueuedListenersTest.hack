namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\JobQueue;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Testing\Fakes\QueueFake;

/**
 * Port of laravel/framework tests/Integration/Queue/QueuedListenersTest.php.
 *
 * A queued listener is registered with listenQueued() (a job name, an
 * event codec and the listener), and its shouldQueue() method becomes the
 * 'when' option. Queue::fake() becomes a QueueFake on a JobQueue over an
 * in-memory SQLite database. The queued listener job is
 * "event.<listener>", so Laravel's assertPushed(CallQueuedListener::class,
 * fn => $job->class == ...) checks become assertPushed() of that job name,
 * and the typed-closure filter on the event reads the encoded event from
 * the queued payload.
 */
final class QueuedListenersTest extends TestCase {
    const string SHOULD_QUEUE = 'QueuedListenersTestListenerShouldQueue';
    const string SHOULD_NOT_QUEUE = 'QueuedListenersTestListenerShouldNotQueue';

    public async function testListenersCanBeQueuedOptionally(
    ): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        $jobs = new JobQueue($db);
        $queue = new QueueFake($jobs);
        $events = new Dispatcher<QueuedListenersTestEvent>();
        foreach (
            dict[self::SHOULD_QUEUE => true, self::SHOULD_NOT_QUEUE => false] as
                $listener => $shouldQueue
        ) {
            $events->listenQueued(
                $jobs,
                $listener,
                $event ==> (string)$event->value,
                $payload ==> new QueuedListenersTestEvent((int)$payload),
                async $_ ==> {},
                0,
                shape('when' => $_ ==> $shouldQueue),
            );
        }

        await $events->dispatch(new QueuedListenersTestEvent());

        $queue->assertPushed('event.'.self::SHOULD_QUEUE);
        self::assertCount(1, $queue->listenersPushed(self::SHOULD_QUEUE));
        self::assertCount(
            0,
            $queue->listenersPushed(
                self::SHOULD_QUEUE,
                ($_job, $queue, $_data) ==> $queue === 'not-a-real-queue',
            ),
        );
        self::assertCount(
            1,
            $queue->listenersPushed(
                self::SHOULD_QUEUE,
                ($job, $_queue, $_data) ==> $job['payload'] === '100',
            ),
        );
        $queue->assertNotPushed('event.'.self::SHOULD_NOT_QUEUE);
        self::assertCount(0, $queue->listenersPushed(self::SHOULD_NOT_QUEUE));
        $queue->stopIntercepting();
        await $db->close();
    }
}

final class QueuedListenersTestEvent {
    public function __construct(public int $value = 100) {}
}

<<__EntryPoint>>
async function laravel_integration_queue_queued_listeners_test(
): Awaitable<void> {
    await (new QueuedListenersTest())->run();
}
