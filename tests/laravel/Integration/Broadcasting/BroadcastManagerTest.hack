namespace Hacklar\Test\Laravel\Integration\Broadcasting;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Broadcasting\{BroadcastEvent, BroadcastManager, Channel};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Broadcasting\{
    ShouldBroadcast,
    ShouldBroadcastNow,
    ShouldRescue,
};
use type Illuminate\Contracts\Bus\{Dispatcher, QueueingDispatcher};
use type Illuminate\Queue\Attributes\{Connection, Queue};
use type Illuminate\Support\Testing\Fakes\BusFake;

/**
 * Port of laravel/framework
 * tests/Integration/Broadcasting/BroadcastManagerTest.php.
 *
 * Hack differences: the manager is built over a container whose bus
 * dispatcher is a BusFake, without Testbench. Broadcasts sent now go
 * through the bus's dispatchNow() (recorded as a closure); queued
 * broadcasts are pushed through the bus's dispatchToQueue() as the
 * BroadcastEvent::JOB command, so the fake's dispatched commands stand in
 * for Laravel's Queue::assertPushed(). Queue routes are replaced by the
 * event class's Queue and Connection attributes, which the manager reads
 * first. Custom driver creators receive the container and config, as
 * Hack closures cannot be bound to the manager.
 * Left out: the unique-event cases (covered with the lock in
 * tests/broadcasting), the backed-enum connection cases (connection names
 * are strings), the closure-binding cases and the Mercure configuration
 * cases (covered in MercureBroadcasterTest).
 */
final class BroadcastManagerTest extends TestCase {
    private BusFake $bus;
    private BroadcastManager $manager;

    public function __construct() {
        $this->bus = new BusFake();
        $this->manager = new BroadcastManager(new Container());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->bus = new BusFake();
        $app = new Container();
        $app->instance<Dispatcher>($this->bus);
        $app->instance<QueueingDispatcher>($this->bus);
        $this->manager = new BroadcastManager($app, shape(
            'default' => 'null',
            'connections' => dict['null' => shape('driver' => 'null')],
        ));
    }

    public async function testEventCanBeBroadcastNow(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEventNow());

        $this->bus->assertDispatched('Closure');
        $this->bus->assertNotDispatched(BroadcastEvent::JOB);
    }

    public async function testEventsCanBeBroadcast(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEvent());

        $this->bus->assertNotDispatched('Closure');
        $this->bus->assertDispatched(BroadcastEvent::JOB);
    }

    public async function testEventsCanBeBroadcastUsingQueueAttributes(
    ): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestRoutedEvent());

        $this->bus->assertDispatched(
            BroadcastEvent::JOB,
            $job ==> $job is QueuedCommand &&
                $job->queue === 'broadcast-queue' &&
                $job->connection === 'broadcast-connection',
        );
    }

    public async function testEventsCanBeRescued(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEventRescue());

        $this->bus->assertNotDispatched('Closure');
        $this->bus->assertDispatched(BroadcastEvent::JOB);
    }

    public async function testNowEventsCanBeRescued(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEventNowRescue());

        $this->bus->assertDispatched('Closure');
        $this->bus->assertNotDispatched(BroadcastEvent::JOB);
    }

    public function testThrowExceptionWhenUnknownStoreIsUsed(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $this->manager->connection('alien_connection'),
            'Broadcast connection [alien_connection] is not defined.',
        );
    }

    public function testCustomDriverReceivesTheContainerAndConfig(): void {
        $manager = new BroadcastManager(new Container(), shape(
            'default' => 'custom',
            'connections' => dict['custom' => shape('driver' => 'custom')],
        ));
        $seen = new \HH\Lib\Ref(null);
        $manager->extend('custom', ($_app, $config) ==> {
            $seen->value = $config['driver'] ?? null;
            return new \Illuminate\Broadcasting\Broadcasters\NullBroadcaster();
        });

        self::assertInstanceOf(
            \Illuminate\Broadcasting\Broadcasters\NullBroadcaster::class,
            $manager->connection(),
        );
        self::assertSame('custom', $seen->value);
    }

    public function testThrowExceptionWhenDriverCreationFails(): void {
        $manager = new BroadcastManager(new Container(), shape(
            'default' => 'log_connection_1',
            'connections' => dict[
                'log_connection_1' => shape('driver' => 'pusher'),
            ],
        ));

        self::assertThrows(
            \RuntimeException::class,
            () ==> $manager->connection('log_connection_1'),
        );
    }

    public function testReverbUsesThePusherDriver(): void {
        $manager = new BroadcastManager(new Container(), shape(
            'default' => 'reverb',
            'connections' => dict[
                'reverb' => shape(
                    'driver' => 'reverb',
                    'key' => 'key',
                    'secret' => 'secret',
                    'app_id' => 'id',
                ),
            ],
        ));

        self::assertInstanceOf(
            \Illuminate\Broadcasting\Broadcasters\PusherBroadcaster::class,
            $manager->connection(),
        );
    }
}

<<__Sealed(
    BroadcastManagerTestEventNow::class,
    BroadcastManagerTestEventRescue::class,
    BroadcastManagerTestEventNowRescue::class,
    BroadcastManagerTestRoutedEvent::class,
)>>
class BroadcastManagerTestEvent implements ShouldBroadcast {
    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }
}

final class BroadcastManagerTestEventNow
    extends BroadcastManagerTestEvent
    implements ShouldBroadcastNow {}

final class BroadcastManagerTestEventRescue
    extends BroadcastManagerTestEvent
    implements ShouldRescue {}

final class BroadcastManagerTestEventNowRescue
    extends BroadcastManagerTestEvent
    implements ShouldBroadcastNow, ShouldRescue {}

<<Queue('broadcast-queue'), Connection('broadcast-connection')>>
final class BroadcastManagerTestRoutedEvent extends BroadcastManagerTestEvent {}

<<__EntryPoint>>
async function laravel_integration_broadcasting_broadcast_manager_test(
): Awaitable<void> {
    await (new BroadcastManagerTest())->run();
}
