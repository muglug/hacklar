namespace Hacklar\Test\Laravel\Integration\Broadcasting;

use namespace HH\Lib\{C, Dict, Vec};
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Broadcasting\{
    AnonymousEvent,
    BroadcastEvent,
    BroadcastManager,
    Channel,
    PresenceChannel,
    PrivateChannel,
};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Broadcasting\Factory as BroadcastingFactory;
use type Illuminate\Contracts\Bus\{Dispatcher, QueueingDispatcher};
use type Illuminate\Http\Request;
use type Illuminate\Support\Testing\Fakes\BusFake;

/**
 * Port of laravel/framework tests/Integration/Broadcasting/SendingBroadcastsViaAnonymousEventTest.php.
 *
 * Hack differences:
 * - Event::fake() and assertDispatched(AnonymousEvent::class) become a
 *   BusFake bound in the manager's container: a queued broadcast is the
 *   BroadcastEvent::JOB command, whose JSON snapshot carries the event's
 *   name, channel names, connections and payload (with the socket), and a
 *   broadcast sent now is dispatched as a closure (dispatchNow()). Laravel
 *   reads the event's protected connection through reflection; the port
 *   reads the snapshot's connections. The snapshot's payload carries the
 *   socket beside broadcastWith(), as Laravel's job payload does; the
 *   helper splits it off.
 * - on() takes Channel objects; a plain channel name is new Channel(name).
 *   A PrivateChannel or PresenceChannel is checked by its prefixed name.
 * - The X-Socket-ID header must be a Pusher socket ID ("1234.5678"); the
 *   port rejects other values, so '12345' is replaced.
 */
final class SendingBroadcastsViaAnonymousEventTest extends TestCase {
    private BusFake $bus;
    private BroadcastManager $manager;
    private Container $app;

    public function __construct() {
        $this->bus = new BusFake();
        $this->app = new Container();
        $this->manager = new BroadcastManager($this->app);
    }

    <<__Override>>
    protected function setUp(): void {
        $this->bus = new BusFake();
        $this->app = new Container();
        $this->app->instance<Dispatcher>($this->bus);
        $this->app->instance<QueueingDispatcher>($this->bus);
        Container::setInstance($this->app);
        $this->manager = new BroadcastManager(
            $this->app,
            shape(
                'default' => 'null',
                'connections' => dict[
                    'null' => shape('driver' => 'null'),
                    'pusher' => shape('driver' => 'null'),
                ],
            ),
        );
        $this->app->instance<BroadcastingFactory>($this->manager);
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function testBroadcastIsSent(): Awaitable<void> {
        await $this->manager
            ->on(vec[new Channel('test-channel')])
            ->with(dict['some' => 'data'])
            ->as('test-event')
            ->send();

        $broadcast = $this->queued();
        self::assertSame(vec[null], $broadcast['connections']);
        self::assertSame(vec['test-channel'], $broadcast['channels']);
        self::assertSame('test-event', $broadcast['name']);
        self::assertSame(dict['some' => 'data'], $broadcast['payload']);
    }

    public async function testBroadcastIsSentNow(): Awaitable<void> {
        await $this->manager
            ->on(vec[new Channel('test-channel')])
            ->with(dict['some' => 'data'])
            ->as('test-event')
            ->sendNow();

        $this->bus->assertDispatched('Closure');
        $this->bus->assertNotDispatched(BroadcastEvent::JOB);
    }

    public async function testDefaultNameIsSet(): Awaitable<void> {
        await $this->manager
            ->on(vec[new Channel('test-channel')])
            ->with(dict['some' => 'data'])
            ->send();

        self::assertSame('AnonymousEvent', $this->queued()['name']);
    }

    public async function testDefaultPayloadIsSet(): Awaitable<void> {
        await $this->manager->on(vec[new Channel('test-channel')])->send();

        self::assertSame(dict[], $this->queued()['payload']);
    }

    public async function testSendToMultipleChannels(): Awaitable<void> {
        await $this->manager
            ->on(vec[
                new Channel('test-channel'),
                new PrivateChannel('test-channel'),
                new Channel('presence-test-channel'),
            ])
            ->send();

        self::assertSame(
            vec[
                'test-channel',
                'private-test-channel',
                'presence-test-channel',
            ],
            $this->queued()['channels'],
        );
    }

    public async function testSendViaANonDefaultConnection(): Awaitable<void> {
        await $this->manager
            ->on(vec[new Channel('test-channel')])
            ->via('pusher')
            ->send();

        self::assertSame(vec['pusher'], $this->queued()['connections']);
    }

    public async function testSendToOthersOnly(): Awaitable<void> {
        $this->app->instance<Request>(Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_X_SOCKET_ID' => '1234.5678'],
        ));

        await $this->manager->on(vec[new Channel('test-channel')])->send();

        self::assertNull($this->queued(0)['socket']);

        await $this->manager
            ->on(vec[new Channel('test-channel')])
            ->toOthers()
            ->send();

        self::assertSame('1234.5678', $this->queued(1)['socket']);
    }

    public async function testSendToPrivateChannel(): Awaitable<void> {
        await $this->manager->private('test-channel')->send();

        self::assertSame(
            vec['private-test-channel'],
            $this->queued()['channels'],
        );
    }

    public async function testSendToPresenceChannel(): Awaitable<void> {
        await $this->manager->presence('test-channel')->send();

        self::assertSame(
            vec['presence-test-channel'],
            $this->queued()['channels'],
        );
    }

    // The snapshot of the queued broadcast job at the given position.
    private function queued(int $index = 0): shape(
        'name' => string,
        'channels' => vec<?string>,
        'connections' => vec<?string>,
        'payload' => dict<string, mixed>,
        'socket' => mixed,
    ) {
        $jobs = $this->bus->dispatched(BroadcastEvent::JOB);
        self::assertGreaterThan($index, C\count($jobs));
        $fields = QueuedCommand::stringKeyed(QueuedCommand::decodeJson(
            ($jobs[$index] as QueuedCommand)->entry['payload'],
        ));
        self::assertSame(nameof AnonymousEvent, $fields['event'] ?? null);
        $payload = QueuedCommand::stringKeyed($fields['payload'] ?? null);
        return shape(
            'name' => ($fields['name'] ?? null) as string,
            'channels' => Vec\map(
                ($fields['channels'] ?? null) as vec<_>,
                $c ==> $c as ?string,
            ),
            'connections' => Vec\map(
                ($fields['connections'] ?? null) as vec<_>,
                $c ==> $c as ?string,
            ),
            'payload' => Dict\filter_keys($payload, $key ==> $key !== 'socket'),
            'socket' => $payload['socket'] ?? null,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_broadcasting_sending_broadcasts_via_anonymous_event_test(
): Awaitable<void> {
    await (new SendingBroadcastsViaAnonymousEventTest())->run();
}
