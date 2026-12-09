namespace Hacklar\Test\Laravel\Integration\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\{NotifiableEntity, NotificationChannel};
use type HH\Lib\Ref;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Notifications\Dispatcher;
use type Illuminate\Notifications\{
    AnonymousNotifiable,
    ChannelManager,
    Notification,
};
use type Illuminate\Support\Facades\{
    Facade,
    Notification as NotificationFacade,
};
use type Illuminate\Support\Testing\Fakes\NotificationFake;

final class TestMailNotificationForAnonymousNotifiable extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['testchannel', 'anothertestchannel'];
    }
}

// TestCustomChannel and AnotherTestCustomChannel: each records the route
// the notifiable gives for its channel.
final class SendingNotificationsViaAnonymousNotifiableTestChannel
    implements NotificationChannel {
    public function __construct(
        private string $channel,
        private Ref<vec<mixed>> $routes,
    ) {}

    public async function send(
        NotifiableEntity $notifiable,
        Notification $_notification,
    ): Awaitable<mixed> {
        $this->routes->value[] =
            $notifiable->routeNotificationFor($this->channel);
        return null;
    }
}

/**
 * Port of laravel/framework tests/Integration/Notifications/SendingNotificationsViaAnonymousNotifiableTest.php.
 *
 * The channels are named drivers registered with ChannelManager::extend(),
 * where Laravel's via() returns channel classes; they record routes in a
 * Ref rather than $_SERVER['__notifiable.route']. The facade's application
 * is a container with the manager bound as the notification dispatcher.
 * The fake's locale() is called on the fake Notification::fake() returns:
 * the facade's locale() returns the ChannelManager, which the fake is not.
 * The fake's filter receives the notification and channels, so the
 * notifiable and locale are read from sentNotifications().
 */
final class SendingNotificationsViaAnonymousNotifiableTest extends TestCase {
    private Ref<vec<mixed>> $routes;

    public function __construct() {
        $this->routes = new Ref(vec[]);
    }

    <<__Override>>
    protected function setUp(): void {
        $this->routes = new Ref(vec[]);
        $container = new Container();
        $manager = new ChannelManager($container);
        foreach (vec['testchannel', 'anothertestchannel'] as $channel) {
            $routes = $this->routes;
            $manager->extend(
                $channel,
                $_ ==>
                    new SendingNotificationsViaAnonymousNotifiableTestChannel(
                        $channel,
                        $routes,
                    ),
            );
        }
        $container->instance<ChannelManager>($manager);
        $container->instance<Dispatcher>($manager);
        Container::setInstance($container);
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication($container);
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
        Container::setInstance(null);
    }

    public async function testMailIsSent(): Awaitable<void> {
        $notifiable = (new AnonymousNotifiable())
            ->route('testchannel', 'enzo')
            ->route('anothertestchannel', 'enzo@deepblue.com');

        await NotificationFacade::send(
            $notifiable,
            new TestMailNotificationForAnonymousNotifiable(),
        );

        self::assertEquals(
            vec['enzo', 'enzo@deepblue.com'],
            $this->routes->value,
        );
    }

    public async function testAnonymousNotifiableWithMultipleRoutes(
    ): Awaitable<void> {
        await NotificationFacade::routes(dict[
            'testchannel' => 'enzo',
            'anothertestchannel' => 'enzo@deepblue.com',
        ])->notify(new TestMailNotificationForAnonymousNotifiable());

        self::assertEquals(
            vec['enzo', 'enzo@deepblue.com'],
            $this->routes->value,
        );
    }

    public async function testFaking(): Awaitable<void> {
        $fake = NotificationFacade::fake();

        self::assertInstanceOf(NotificationFake::class, $fake);

        $notifiable = (new AnonymousNotifiable())
            ->route('testchannel', 'enzo')
            ->route('anothertestchannel', 'enzo@deepblue.com');

        await $fake->locale('it')
            ->send(
                $notifiable,
                new TestMailNotificationForAnonymousNotifiable(),
            );

        $fake->assertSentTo(
            new AnonymousNotifiable(),
            TestMailNotificationForAnonymousNotifiable::class,
        );
        $sent = $fake->sentNotifications()[0];
        $sentTo = $sent['notifiable'] as AnonymousNotifiable;
        self::assertSame('enzo', ($sentTo->routes['testchannel'] ?? null));
        self::assertSame(
            'enzo@deepblue.com',
            ($sentTo->routes['anothertestchannel'] ?? null),
        );
        self::assertSame('it', $sent['locale']);
        self::assertEmpty($this->routes->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_notifications_sending_notifications_via_anonymous_notifiable_test(
): Awaitable<void> {
    await (new SendingNotificationsViaAnonymousNotifiableTest())->run();
}
