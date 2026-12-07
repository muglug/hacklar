namespace Hacklar\Test\Laravel\Events;

use namespace Hacklar;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Events\Fixtures\ExampleEvent;
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Events/BroadcastedEventsTest.php.
 *
 * Laravel's dispatcher checks for ShouldBroadcast and broadcastWhen()
 * itself and queues the event on the container's BroadcastFactory. Here
 * EventBroadcasts::listen() adds a broadcast hook to the dispatcher with
 * a function that describes the event as a message (channels, name and
 * payload) or returns null to skip it, which is where these tests read
 * broadcastOn(), broadcastAs(), broadcastWith() and broadcastWhen() from
 * a test base class. The hook runs before the listeners, as Laravel
 * broadcasts before calling them. EventBroadcasts' interceptor records
 * the messages in place of the BroadcastManager double, so nothing is
 * queued.
 *
 * Left out:
 * - testBroadcastWithCustomConnectionName: broadcasts have no connection
 *   name; they are queued on the JobQueue given to EventBroadcasts.
 * - testEventBroadcastsUsingNamedArguments: the Dispatchable trait's
 *   static broadcast() resolves the factory from the container.
 */
final class BroadcastedEventsTest extends TestCase {
    private vec<Hacklar\BroadcastMessage> $broadcasts = vec[];

    public async function testShouldBroadcastSuccess(): Awaitable<void> {
        $d = await $this->broadcastingDispatcher();

        await $d->dispatch(new BroadcastEvent());
        self::assertCount(1, $this->broadcasts);

        await $d->dispatch(new AlwaysBroadcastEvent());
        self::assertCount(2, $this->broadcasts);
    }

    public async function testShouldBroadcastAsQueuedAndCallNormalListeners(
    ): Awaitable<void> {
        $test = new Ref<mixed>(null);
        $d = await $this->broadcastingDispatcher();

        $d->listen(async $payload ==> {
            $test->value = $payload;
            // The broadcast hook ran before the listener.
            self::assertCount(1, $this->broadcasts);
        });

        $e = new AlwaysBroadcastEvent();
        await $d->dispatch($e);

        self::assertSame($e, $test->value);
        self::assertCount(1, $this->broadcasts);
    }

    public async function testShouldBroadcastFail(): Awaitable<void> {
        $d = await $this->broadcastingDispatcher();

        await $d->dispatch(new BroadcastFalseCondition());
        await $d->dispatch(new ExampleEvent());

        self::assertCount(0, $this->broadcasts);
    }

    public async function testBroadcastWithMultipleChannels(): Awaitable<void> {
        $d = await $this->broadcastingDispatcher();

        await $d->dispatch(new MultipleChannelsBroadcastEvent());

        self::assertCount(1, $this->broadcasts);
        self::assertSame(
            vec['channel-1', 'channel-2'],
            $this->broadcasts[0]['channels'],
        );
    }

    public async function testBroadcastWithCustomEventName(): Awaitable<void> {
        $d = await $this->broadcastingDispatcher();

        await $d->dispatch(new CustomNameBroadcastEvent());

        self::assertCount(1, $this->broadcasts);
        self::assertSame('custom-event-name', $this->broadcasts[0]['event']);
    }

    public async function testBroadcastWithCustomPayload(): Awaitable<void> {
        $d = await $this->broadcastingDispatcher();

        await $d->dispatch(new CustomPayloadBroadcastEvent());

        self::assertCount(1, $this->broadcasts);
        self::assertSame(
            dict['custom' => 'test-data'],
            $this->broadcasts[0]['payload'],
        );
    }

    private async function broadcastingDispatcher(
    ): Awaitable<Dispatcher<nonnull>> {
        $this->broadcasts = vec[];
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        $broadcasts = new Hacklar\EventBroadcasts(
            new Hacklar\JobQueue($db),
            async $_message ==> {},
        );
        $broadcasts->intercept($message ==> {
            $this->broadcasts[] = $message;
        });
        $d = new Dispatcher<nonnull>();
        $broadcasts->listen($d, $event ==> {
            if (!($event is TestBroadcastEvent) || !$event->broadcastWhen())
                return null;
            return shape(
                'channels' => $event->broadcastOn(),
                'event' => $event->broadcastAs(),
                'payload' => $event->broadcastWith(),
            );
        });
        return $d;
    }
}

// The parts of Laravel's ShouldBroadcast these tests read, with
// Laravel's defaults.
abstract class TestBroadcastEvent {
    abstract public function broadcastOn(): vec<string>;

    public function broadcastWhen(): bool {
        return true;
    }

    public function broadcastAs(): string {
        return nameof static;
    }

    public function broadcastWith(): dict<arraykey, mixed> {
        return dict[];
    }
}

<<__Sealed(BroadcastFalseCondition::class)>>
class BroadcastEvent extends TestBroadcastEvent {
    <<__Override>>
    public function broadcastOn(): vec<string> {
        return vec['test-channel'];
    }

    <<__Override>>
    public function broadcastWhen(): bool {
        return true;
    }
}

final class AlwaysBroadcastEvent extends TestBroadcastEvent {
    <<__Override>>
    public function broadcastOn(): vec<string> {
        return vec['test-channel'];
    }
}

final class BroadcastFalseCondition extends BroadcastEvent {
    <<__Override>>
    public function broadcastWhen(): bool {
        return false;
    }
}

final class MultipleChannelsBroadcastEvent extends TestBroadcastEvent {
    <<__Override>>
    public function broadcastOn(): vec<string> {
        return vec['channel-1', 'channel-2'];
    }
}

final class CustomNameBroadcastEvent extends TestBroadcastEvent {
    <<__Override>>
    public function broadcastOn(): vec<string> {
        return vec['test-channel'];
    }

    <<__Override>>
    public function broadcastAs(): string {
        return 'custom-event-name';
    }
}

final class CustomPayloadBroadcastEvent extends TestBroadcastEvent {
    public string $customData = 'test-data';

    <<__Override>>
    public function broadcastOn(): vec<string> {
        return vec['test-channel'];
    }

    <<__Override>>
    public function broadcastWith(): dict<arraykey, mixed> {
        return dict['custom' => $this->customData];
    }
}

<<__EntryPoint>>
async function laravel_events_broadcasted_events_test(): Awaitable<void> {
    await (new BroadcastedEventsTest())->run();
}
