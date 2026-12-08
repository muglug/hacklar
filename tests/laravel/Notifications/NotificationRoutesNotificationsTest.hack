namespace Hacklar\Test\Laravel\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Notifications\{Dispatcher, Notifiables};
use type Illuminate\Notifications\{AnonymousNotifiable, Notification};

/**
 * Port of laravel/framework tests/Notifications/NotificationRoutesNotificationsTest.php.
 *
 * Hack differences:
 * - The Dispatcher double records the send() and sendNow() calls.
 * - The notification is a Notification, not a stdClass.
 * - routeNotificationFor{Driver}() methods are not found by name, and the
 *   email property is not read: the test notifiable overrides
 *   routeNotificationFor() for 'foo' and routeNotificationForMail().
 * - Notification::route() (the facade) is AnonymousNotifiable::route().
 * Nothing is left out.
 */
final class NotificationRoutesNotificationsTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function testNotificationCanBeDispatched(): Awaitable<void> {
        $container = new Container();
        $factory = new RecordingNotificationDispatcher();
        $container->instance<Dispatcher>($factory);
        $notifiable = new RoutesNotificationsTestInstance();
        $instance = new Notification();
        Container::setInstance($container);

        await $notifiable->notify($instance);

        self::assertCount(1, $factory->sent);
        self::assertSame($notifiable, $factory->sent[0][0]);
        self::assertSame($instance, $factory->sent[0][1]);
    }

    public async function testNotificationCanBeSentNow(): Awaitable<void> {
        $container = new Container();
        $factory = new RecordingNotificationDispatcher();
        $container->instance<Dispatcher>($factory);
        $notifiable = new RoutesNotificationsTestInstance();
        $instance = new Notification();
        Container::setInstance($container);

        await $notifiable->notifyNow($instance);

        self::assertCount(1, $factory->sentNow);
        self::assertSame($notifiable, $factory->sentNow[0][0]);
        self::assertSame($instance, $factory->sentNow[0][1]);
        self::assertNull($factory->sentNow[0][2]);
    }

    public function testNotificationOptionRouting(): void {
        $instance = new RoutesNotificationsTestInstance();

        self::assertSame('bar', $instance->routeNotificationFor('foo'));
        self::assertSame(
            'taylor@laravel.com',
            $instance->routeNotificationFor('mail'),
        );
    }

    public function testOnDemandNotificationsCannotUseDatabaseChannel(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new AnonymousNotifiable())->route('database', 'foo'),
            'The database channel does not support on-demand notifications.',
        );
    }
}

final class RecordingNotificationDispatcher implements Dispatcher {
    public vec<(Notifiables, Notification)> $sent = vec[];
    public vec<(Notifiables, Notification, ?vec<string>)> $sentNow = vec[];

    public async function send(
        Notifiables $notifiables,
        Notification $notification,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<void> {
        $this->sent[] = tuple($notifiables, $notification);
    }

    public async function sendNow(
        Notifiables $notifiables,
        Notification $notification,
        ?vec<string> $channels = null,
    ): Awaitable<void> {
        $this->sentNow[] = tuple($notifiables, $notification, $channels);
    }
}

final class RoutesNotificationsTestInstance implements NotifiableEntity {
    use \Illuminate\Notifications\RoutesNotifications;

    protected string $email = 'taylor@laravel.com';

    <<__Override>>
    public function routeNotificationFor(
        string $driver,
        ?Notification $notification = null,
    ): mixed {
        if ($driver === 'foo') return 'bar';
        if ($driver === 'mail')
            return $this->routeNotificationForMail($notification);
        return null;
    }

    <<__Override>>
    public function routeNotificationForMail(
        ?Notification $_notification,
    ): mixed {
        return $this->email;
    }
}

<<__EntryPoint>>
async function laravel_notifications_routes_notifications_test(
): Awaitable<void> {
    await (new NotificationRoutesNotificationsTest())->run();
}
