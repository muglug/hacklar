namespace Hacklar\Test\Laravel\Events;

use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Events\Fixtures\ExampleEvent;
use type HH\Lib\Ref;
use type Illuminate\Broadcasting\Channel;
use type Illuminate\Contracts\Broadcasting\ShouldBroadcast;
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Events/BroadcastedEventsTest.php.
 *
 * Hack differences:
 * - Laravel's Double of the container and BroadcastManager is a container
 *   with a recording Contracts\Broadcasting\Factory bound; the dispatcher
 *   calls its queue() with the event, as Laravel's does. The tests read the
 *   queued event's channels, name and payload through the BroadcastEvent
 *   snapshot.
 * - The optional broadcastWhen(), broadcastAs(), broadcastWith() and
 *   broadcastQueueConnection() methods are HackCompat\Broadcasting
 *   interfaces, and broadcastOn() returns Channel objects.
 * - shouldBroadcast() is protected and the dispatcher is sealed, so the
 *   tests that call it through Laravel's anonymous subclass dispatch the
 *   event and check whether the factory queued it.
 *
 * Left out:
 * - testEventBroadcastsUsingNamedArguments: the Dispatchable trait's static
 *   broadcast() and named arguments are not ported.
 */
final class BroadcastedEventsTest extends TestCase {
    public async function testShouldBroadcastSuccess(): Awaitable<void> {
        $factory = new RecordingBroadcastFactory();
        $d = self::dispatcher($factory);

        await $d->dispatch(new BroadcastEvent());
        self::assertCount(1, $factory->queued);

        await $d->dispatch(new AlwaysBroadcastEvent());
        self::assertCount(2, $factory->queued);
    }

    public async function testShouldBroadcastAsQueuedAndCallNormalListeners(
    ): Awaitable<void> {
        $factory = new RecordingBroadcastFactory();
        $d = self::dispatcher($factory);
        $test = new Ref<mixed>(null);
        $d->listen(async $payload ==> {
            $test->value = $payload;
            // The broadcast was queued before the listener ran.
            self::assertCount(1, $factory->queued);
        });

        $e = new AlwaysBroadcastEvent();
        await $d->dispatch($e);

        self::assertSame($e, $test->value);
        self::assertCount(1, $factory->queued);
    }

    public async function testShouldBroadcastFail(): Awaitable<void> {
        $factory = new RecordingBroadcastFactory();
        $d = self::dispatcher($factory);

        await $d->dispatch(new BroadcastFalseCondition());
        await $d->dispatch(new ExampleEvent());

        self::assertCount(0, $factory->queued);
    }

    public async function testBroadcastWithMultipleChannels(): Awaitable<void> {
        $factory = new RecordingBroadcastFactory();
        await self::dispatcher($factory)->dispatch(
            new MultipleChannelsBroadcastEvent(),
        );

        self::assertCount(1, $factory->queued);
        self::assertSame(
            vec['channel-1', 'channel-2'],
            self::snapshot($factory)['channels'],
        );
    }

    public async function testBroadcastWithCustomConnectionName(
    ): Awaitable<void> {
        $factory = new RecordingBroadcastFactory();
        await self::dispatcher($factory)->dispatch(
            new CustomConnectionBroadcastEvent(),
        );

        self::assertCount(1, $factory->queued);
        $event = $factory->queued[0];
        self::assertSame(
            'custom-connection',
            $event is \HackCompat\Broadcasting\HasBroadcastQueue
                ? $event->broadcastQueueConnection()
                : null,
        );
    }

    public async function testBroadcastWithCustomEventName(): Awaitable<void> {
        $factory = new RecordingBroadcastFactory();
        await self::dispatcher($factory)->dispatch(
            new CustomNameBroadcastEvent(),
        );

        self::assertCount(1, $factory->queued);
        self::assertSame('custom-event-name', self::snapshot($factory)['name']);
    }

    public async function testBroadcastWithCustomPayload(): Awaitable<void> {
        $factory = new RecordingBroadcastFactory();
        await self::dispatcher($factory)->dispatch(
            new CustomPayloadBroadcastEvent(),
        );

        self::assertCount(1, $factory->queued);
        self::assertSame(
            dict['custom' => 'test-data', 'socket' => null],
            self::snapshot($factory)['payload'],
        );
    }

    private static function dispatcher(
        RecordingBroadcastFactory $factory,
    ): Dispatcher<nonnull> {
        $container = new \Illuminate\Container\Container();
        $container->instance<\Illuminate\Contracts\Broadcasting\Factory>(
            $factory,
        );
        return new Dispatcher<nonnull>($container);
    }

    private static function snapshot(
        RecordingBroadcastFactory $factory,
    ): \Illuminate\Broadcasting\QueuedBroadcast {
        return
            (new \Illuminate\Broadcasting\BroadcastEvent($factory->queued[0]))
                ->broadcast;
    }
}

// Records the events the dispatcher queues, in place of Laravel's
// BroadcastManager double.
final class RecordingBroadcastFactory
    implements \Illuminate\Contracts\Broadcasting\Factory {
    public vec<ShouldBroadcast> $queued = vec[];

    public function connection(
        ?string $_name = null,
    ): \Illuminate\Contracts\Broadcasting\Broadcaster {
        return new \Illuminate\Broadcasting\Broadcasters\NullBroadcaster();
    }

    public async function queue(
        ShouldBroadcast $event,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<void> {
        $this->queued[] = $event;
    }
}

<<__Sealed(BroadcastFalseCondition::class)>>
class BroadcastEvent
    implements ShouldBroadcast, \HackCompat\Broadcasting\HasBroadcastCondition {
    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }

    public function broadcastWhen(): bool {
        return true;
    }
}

final class AlwaysBroadcastEvent implements ShouldBroadcast {
    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }
}

final class BroadcastFalseCondition extends BroadcastEvent {
    <<__Override>>
    public function broadcastWhen(): bool {
        return false;
    }
}

final class MultipleChannelsBroadcastEvent implements ShouldBroadcast {
    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('channel-1'), new Channel('channel-2')];
    }
}

final class CustomConnectionBroadcastEvent
    implements ShouldBroadcast, \HackCompat\Broadcasting\HasBroadcastQueue {
    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }

    public function broadcastQueue(): ?string {
        return null;
    }

    public function broadcastQueueConnection(): ?string {
        return 'custom-connection';
    }
}

final class CustomNameBroadcastEvent
    implements ShouldBroadcast, \HackCompat\Broadcasting\HasBroadcastName {
    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }

    public function broadcastAs(): string {
        return 'custom-event-name';
    }
}

final class CustomPayloadBroadcastEvent
    implements ShouldBroadcast, \HackCompat\Broadcasting\HasBroadcastPayload {
    public string $customData = 'test-data';

    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }

    public function broadcastWith(): ?dict<string, mixed> {
        return dict['custom' => $this->customData];
    }
}

<<__EntryPoint>>
async function laravel_events_broadcasted_events_test(): Awaitable<void> {
    await (new BroadcastedEventsTest())->run();
}
