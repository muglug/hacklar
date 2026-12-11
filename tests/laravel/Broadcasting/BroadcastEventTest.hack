namespace Hacklar\Test\Laravel\Broadcasting;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Broadcasting\{
    BroadcastEvent,
    Channel,
    UniqueBroadcastEvent,
};
use type Illuminate\Contracts\Broadcasting\{
    Broadcaster,
    Factory as BroadcastingFactory,
    ShouldBroadcast,
};
use type Illuminate\Http\Request;

type BroadcastCall = (?string, vec<string>, string, dict<string, mixed>);

/**
 * Port of laravel/framework tests/Broadcasting/BroadcastEventTest.php.
 *
 * Hack differences:
 * - The Broadcaster and Factory doubles are a recording factory whose
 *   broadcaster records each call with the connection it was resolved for.
 * - broadcastAs(), broadcastWith(), broadcastConnections() and uniqueFor()
 *   are the HackCompat\Broadcasting interfaces Laravel finds with
 *   method_exists; broadcastOn() returns Channel objects. The payload
 *   without broadcastWith() is the event's public properties, with
 *   Arrayable values (the collection) converted.
 * - testSpecificChannelsPerConnection: broadcastOn() returns one vec of
 *   channels, so channels cannot be keyed by connection; the payload still
 *   is.
 *
 * Left out:
 * - testUniqueBroadcastEventReadsUniqueForAttribute,
 *   testUniqueBroadcastEventReadsInheritedUniqueForAttribute and
 *   testUniqueBroadcastEventChildPropertyOverridesInheritedAttribute: the
 *   UniqueFor attribute and the uniqueFor property are not read; the
 *   duration comes from UniqueBroadcast::uniqueFor().
 * - testBroadcastAsBackedEnumResolvesToValue: broadcastAs() returns a
 *   string.
 * - testMiddlewareProxiesMiddlewareFromUnderlyingEvent,
 *   testDeletingWhenMissingModelsCanBeDisabled and
 *   testMiddlewareProxiesFailedHandlerFromUnderlyingEvent: the queued job
 *   carries a snapshot of the event, not the event, so its middleware(),
 *   deleteWhenMissingModels and failed() are not proxied.
 */
final class BroadcastEventTest extends TestCase {
    // Hack addition: Dispatchable::broadcast() begins a pending broadcast
    // on the Broadcast facade's manager.
    public function testDispatchableBroadcastBeginsAPendingBroadcast(): void {
        \Illuminate\Support\Facades\Broadcast::swap(
            new \Illuminate\Broadcasting\BroadcastManager(
                new \Illuminate\Container\Container(),
            ),
        );
        try {
            self::assertInstanceOf(
                \Illuminate\Broadcasting\PendingBroadcast::class,
                (new TestDispatchableBroadcastEvent())->broadcast(),
            );
        } finally {
            \Illuminate\Support\Facades\Broadcast::clearResolvedInstance();
        }
    }

    public function testUniqueBroadcastEventUniqueForMethodOverridesAttribute(
    ): void {
        $job = new UniqueBroadcastEvent(
            new TestBroadcastEventWithUniqueForMethod(),
        );

        self::assertSame(120, $job->uniqueFor);
    }

    public async function testBasicEventBroadcastParameterFormatting(
    ): Awaitable<void> {
        $manager = new RecordingBroadcastingFactory();

        await (new BroadcastEvent(new TestBroadcastEvent()))->handle($manager);

        self::assertEquals(
            vec[tuple(
                null,
                vec['test-channel'],
                nameof TestBroadcastEvent,
                dict[
                    'firstName' => 'Taylor',
                    'lastName' => 'Otwell',
                    'collection' => dict['foo' => 'bar'],
                ],
            )],
            $manager->calls,
        );
    }

    public async function testManualParameterSpecification(): Awaitable<void> {
        $manager = new RecordingBroadcastingFactory();

        await (new BroadcastEvent(new TestBroadcastEventWithManualData()))
            ->handle($manager);

        self::assertEquals(
            vec[tuple(
                null,
                vec['test-channel'],
                nameof TestBroadcastEventWithManualData,
                dict['name' => 'Taylor', 'socket' => null],
            )],
            $manager->calls,
        );
    }

    public async function testSpecificBroadcasterGiven(): Awaitable<void> {
        $manager = new RecordingBroadcastingFactory();

        await (
            new BroadcastEvent(new TestBroadcastEventWithSpecificBroadcaster())
        )->handle($manager);

        self::assertCount(1, $manager->calls);
        self::assertSame('log', $manager->calls[0][0]);
    }

    public async function testSpecificChannelsPerConnection(): Awaitable<void> {
        $manager = new RecordingBroadcastingFactory();

        await (
            new BroadcastEvent(
                new TestBroadcastEventWithChannelsPerConnection(),
            )
        )->handle($manager);

        self::assertEquals(
            vec[
                tuple(
                    'first_connection',
                    vec['test-channel'],
                    nameof TestBroadcastEventWithChannelsPerConnection,
                    dict[
                        'firstName' => 'Taylor',
                        'lastName' => 'Otwell',
                        'collection' => dict['foo' => 'bar'],
                    ],
                ),
                tuple(
                    'second_connection',
                    vec['test-channel'],
                    nameof TestBroadcastEventWithChannelsPerConnection,
                    dict['firstName' => 'Taylor'],
                ),
            ],
            $manager->calls,
        );
    }

    public async function testBroadcastAsStringIsUsedAsEventName(
    ): Awaitable<void> {
        $manager = new RecordingBroadcastingFactory();

        await (new BroadcastEvent(new TestBroadcastEventWithStringName()))
            ->handle($manager);

        self::assertEquals(
            vec[tuple(
                null,
                vec['test-channel'],
                'custom-name',
                dict[
                    'firstName' => 'Taylor',
                    'lastName' => 'Otwell',
                    'collection' => dict['foo' => 'bar'],
                ],
            )],
            $manager->calls,
        );
    }

    public function testDeletesWhenMissingModelsByDefault(): void {
        $job = new BroadcastEvent(new TestBroadcastEvent());

        self::assertTrue($job->deleteWhenMissingModels);
    }
}

final class RecordingBroadcastingFactory implements BroadcastingFactory {
    public vec<BroadcastCall> $calls = vec[];

    public function connection(?string $name = null): Broadcaster {
        return new RecordingContractBroadcaster($this, $name);
    }

    public async function queue(
        ShouldBroadcast $_event,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<void> {}
}

final class RecordingContractBroadcaster implements Broadcaster {
    public function __construct(
        private RecordingBroadcastingFactory $factory,
        private ?string $connection,
    ) {}

    public async function auth(Request $_request): Awaitable<mixed> {
        return null;
    }

    public async function validAuthenticationResponse(
        Request $_request,
        mixed $_result,
    ): Awaitable<mixed> {
        return null;
    }

    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        $this->factory->calls[] =
            tuple($this->connection, $channels, $event, $payload);
    }
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] The fixtures below extend it. */
class TestBroadcastEvent implements ShouldBroadcast {
    public string $firstName = 'Taylor';
    public string $lastName = 'Otwell';
    public \Illuminate\Support\Collection<string, string> $collection;
    /* HAKANA_IGNORE[UnusedPrivateProperty] Private properties are not broadcast. */
    private string $title = 'Developer';

    public function __construct() {
        $this->collection =
            new \Illuminate\Support\Collection(dict['foo' => 'bar']);
    }

    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }
}

final class TestBroadcastEventWithUniqueForMethod
    extends TestBroadcastEvent
    implements \HackCompat\Broadcasting\UniqueBroadcast {
    public function uniqueId(): string {
        return '';
    }

    public function uniqueFor(): int {
        return 120;
    }

    public function uniqueVia(): ?\Illuminate\Cache\Repository {
        return null;
    }
}

final class TestBroadcastEventWithStringName
    extends TestBroadcastEvent
    implements \HackCompat\Broadcasting\HasBroadcastName {
    public function broadcastAs(): string {
        return 'custom-name';
    }
}

final class TestBroadcastEventWithManualData
    extends TestBroadcastEvent
    implements \HackCompat\Broadcasting\HasBroadcastPayload {
    public function broadcastWith(): ?dict<string, mixed> {
        return dict['name' => 'Taylor'];
    }
}

final class TestBroadcastEventWithSpecificBroadcaster
    extends TestBroadcastEvent {
    use \Illuminate\Broadcasting\InteractsWithBroadcasting;

    public function __construct() {
        parent::__construct();
        $this->broadcastVia('log');
    }
}

final class TestBroadcastEventWithChannelsPerConnection
    extends TestBroadcastEvent
    implements
        \HackCompat\Broadcasting\BroadcastsViaConnections,
        \HackCompat\Broadcasting\HasBroadcastPayload {
    public function broadcastConnections(): vec<?string> {
        return vec['first_connection', 'second_connection'];
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function broadcastVia(?string $_connection = null): this {
        return $this;
    }

    public function broadcastWith(): ?dict<string, mixed> {
        return dict[
            'first_connection' => dict[
                'firstName' => 'Taylor',
                'lastName' => 'Otwell',
                'collection' => dict['foo' => 'bar'],
            ],
            'second_connection' => dict['firstName' => 'Taylor'],
        ];
    }
}

final class TestDispatchableBroadcastEvent implements ShouldBroadcast {
    use \Illuminate\Foundation\Events\Dispatchable;

    public static function dispatcher(
    ): \Illuminate\Events\Dispatcher<TestDispatchableBroadcastEvent> {
        return
            new \Illuminate\Events\Dispatcher<TestDispatchableBroadcastEvent>();
    }

    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_broadcast_event_test(): Awaitable<void> {
    await (new BroadcastEventTest())->run();
}
