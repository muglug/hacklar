namespace Hacklar\Test\Laravel\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\{NotifiableEntity, NotificationChannel};
use type HH\Lib\Ref;
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Notifications\{
    ChannelManager,
    Notification,
    NotificationEvent,
    SendQueuedNotifications,
};
use type Illuminate\Notifications\Events\{
    NotificationFailed,
    NotificationSending,
    NotificationSent,
    NotificationSkipped,
};
use type Illuminate\Support\Testing\Fakes\{EventFake, QueueFake};

/**
 * Port of laravel/framework tests/Notifications/NotificationChannelManagerTest.php.
 *
 * Hack differences:
 * - The passthru manager double whose driver() returns a ChannelSpy is a
 *   manager with the spy registered through extend('test').
 * - The event dispatcher is the manager's constructor argument, typed to
 *   the notification events: an EventFake records them, or a Dispatcher
 *   whose listeners check the event class.
 * - Queued notifications go through the container's queueing bus
 *   dispatcher onto a JobQueue, which a QueueFake records; the job is
 *   built from the QueuedNotifications registry, where the queued
 *   notification and notifiable are registered.
 * - The notifiable uses RoutesNotifications: Notifiable also needs a model
 *   for its database notifications.
 * - when() and unless() callbacks receive the manager and the value.
 *
 * Left out:
 * - testChannelCanBeResolvedUsingBackedEnum and
 *   testDriverCanBeResolvedUsingBackedEnum: channels are names, and a
 *   channel class is not constructed from its name.
 * - testSendQueuedNotificationsCanBeOverrideViaContainer: the job class is
 *   not resolved from the container.
 * - The message group and deduplicator cases
 *   (testQueuedNotificationForwardsMessageGroupFromMethodToQueueJob through
 *   testQueuedNotificationForwardsDeduplicationIdMethodToQueueJob): JobQueue
 *   has no message groups or deduplicators.
 *
 * Left out by name:
 * - Message group and deduplicator forwarding (JobQueue has no message
 *   groups or deduplicators):
 *   testQueuedNotificationForwardsMessageGroupFromPropertyOverridingMethodToQueueJob,
 *   testQueuedNotificationForwardsMessageGroupSetToQueueJob,
 *   testQueuedNotificationForwardsMessageGroupSetFromClassToQueueJob,
 *   testQueuedNotificationForwardsDeduplicatorToQueueJob,
 *   testQueuedNotificationForwardsDeduplicatorSetToQueueJob,
 *   testQueuedNotificationForwardsDeduplicatorSetFromClassToQueueJob.
 */
final class NotificationChannelManagerTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function testNotificationCanBeDispatchedToDriver(
    ): Awaitable<void> {
        $events = new EventFake<NotificationEvent>();
        $manager = new ChannelManager(new Container(), $events);
        $driver = new ChannelSpy();
        $manager->extend('test', $_ ==> $driver);
        $notifiable = new NotificationChannelManagerTestNotifiable();

        await $manager->send(
            $notifiable,
            new NotificationChannelManagerTestNotification(),
        );

        self::assertCount(1, $driver->sent);
        self::assertSame($notifiable, $driver->sent[0][0]);
        self::assertInstanceOf(
            NotificationChannelManagerTestNotification::class,
            $driver->sent[0][1],
        );
        self::assertCount(1, $events->dispatched<NotificationSending>());
        self::assertCount(1, $events->dispatched<NotificationSent>());
    }

    public async function testNotificationNotSentOnHalt(): Awaitable<void> {
        $events = new Dispatcher<NotificationEvent>();
        $calls = new Ref(0);
        $skipped = new Ref(0);
        $sent = new Ref(0);
        $events->listen(async $event ==> {
            if ($event is NotificationSending) {
                $halt = $calls->value > 0;
                $calls->value++;
                return $halt;
            }
            if ($event is NotificationSkipped) $skipped->value++;
            if ($event is NotificationSent) $sent->value++;
            return null;
        });
        $manager = new ChannelManager(new Container(), $events);
        $driver = new ChannelSpy();
        $manager->extend('test', $_ ==> $driver);
        $manager->extend('test2', $_ ==> $driver);

        await $manager->send(
            vec[new NotificationChannelManagerTestNotifiable()],
            new NotificationChannelManagerTestNotificationWithTwoChannels(),
        );

        self::assertCount(1, $driver->sent);
        self::assertSame(1, $skipped->value);
        self::assertSame(1, $sent->value);
    }

    public async function testNotificationNotSentWhenCancelled(
    ): Awaitable<void> {
        $events = new EventFake<NotificationEvent>();
        $manager = new ChannelManager(new Container(), $events);
        $driver = new ChannelSpy();
        $manager->extend('test', $_ ==> $driver);

        await $manager->send(
            vec[new NotificationChannelManagerTestNotifiable()],
            new NotificationChannelManagerTestCancelledNotification(),
        );

        self::assertCount(0, $driver->sent);
        self::assertCount(1, $events->dispatched<NotificationSkipped>());
        self::assertCount(0, $events->dispatched<NotificationSent>());
    }

    public async function testNotificationSentWhenNotCancelled(
    ): Awaitable<void> {
        $events = new EventFake<NotificationEvent>();
        $manager = new ChannelManager(new Container(), $events);
        $driver = new ChannelSpy();
        $manager->extend('test', $_ ==> $driver);

        await $manager->send(
            vec[new NotificationChannelManagerTestNotifiable()],
            new NotificationChannelManagerTestNotCancelledNotification(),
        );

        self::assertCount(1, $driver->sent);
        self::assertCount(1, $events->dispatched<NotificationSending>());
        self::assertCount(1, $events->dispatched<NotificationSent>());
    }

    public async function testNotificationNotSentWhenFailed(): Awaitable<void> {
        $events = new EventFake<NotificationEvent>();
        $manager = new ChannelManager(new Container(), $events);
        $driver = new ChannelSpy();
        $driver->exception = new \Exception();
        $manager->extend('test', $_ ==> $driver);

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $manager->send(
                new NotificationChannelManagerTestNotifiable(),
                new NotificationChannelManagerTestNotification(),
            ),
        );

        self::assertCount(1, $events->dispatched<NotificationSending>());
        self::assertCount(1, $events->dispatched<NotificationFailed>());
        self::assertCount(0, $events->dispatched<NotificationSent>());
    }

    public async function testNotificationFailedDispatchedOnlyOnceWhenFailed(
    ): Awaitable<void> {
        $events = new Dispatcher<NotificationEvent>();
        $manager = new ChannelManager(new Container(), $events);
        $manager->extend('test', $_ ==> new FailingChannel($events));
        $failed = new Ref(0);
        $sent = new Ref(0);
        $events->listen(async $event ==> {
            if ($event is NotificationFailed) $failed->value++;
            if ($event is NotificationSent) $sent->value++;
        });

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $manager->send(
                new NotificationChannelManagerTestNotifiable(),
                new NotificationChannelManagerTestNotification(),
            ),
        );

        self::assertSame(1, $failed->value);
        self::assertSame(0, $sent->value);
    }

    public async function testNotificationFailedDispatchedOnlyOnceWhenMultipleFailed(
    ): Awaitable<void> {
        $events = new Dispatcher<NotificationEvent>();
        $manager = new ChannelManager(new Container(), $events);
        $manager->extend('test', $_ ==> new CountingChannel());
        $failed = new Ref(0);
        $sent = new Ref(0);
        $events->listen(async $event ==> {
            if ($event is NotificationFailed) $failed->value++;
            if ($event is NotificationSent) $sent->value++;
        });

        await self::assertThrowsAsync(\Exception::class, async () ==> {
            for ($i = 0; $i < 3; $i++)
                await $manager->send(
                    new NotificationChannelManagerTestNotifiable(),
                    new NotificationChannelManagerTestNotification(),
                );
        });

        self::assertSame(2, $sent->value);
        self::assertSame(1, $failed->value);
    }

    public async function testNotificationCanBeQueued(): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        try {
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                \App\migrations(),
            );
            $jobs = new \Hacklar\JobQueue($db);
            $fakeQueue = new QueueFake($jobs);
            $container = new Container();
            $container->instance<\Illuminate\Encryption\Encrypter>(
                new \Illuminate\Encryption\Encrypter(
                    \HH\Lib\Str\repeat('k', 32),
                    \Hacklar\Cipher::AES256GCM,
                ),
            );
            $container->instance<\Illuminate\Contracts\Bus\QueueingDispatcher>(
                new \Illuminate\Bus\Dispatcher(
                    ($_, $_) ==> $jobs,
                    null,
                    $container,
                ),
            );
            Container::setInstance($container);
            $manager = new ChannelManager($container);
            SendQueuedNotifications::register($jobs, () ==> $manager);
            $manager->queuedNotifications()
                ->notification<
                    NotificationChannelManagerTestQueuedNotification,
                >(
                    $_ ==> null,
                    $_ ==>
                        new NotificationChannelManagerTestQueuedNotification(),
                )
                ->notifiable<NotificationChannelManagerTestNotifiable>(
                    $_ ==> null,
                    async $_ ==> new NotificationChannelManagerTestNotifiable(),
                );

            await $manager->send(
                vec[new NotificationChannelManagerTestNotifiable()],
                new NotificationChannelManagerTestQueuedNotification(),
            );

            self::assertCount(
                1,
                $fakeQueue->jobs(SendQueuedNotifications::JOB),
            );
        } finally {
            await $db->close();
        }
    }

    public async function testAfterSendingMethodAfterSendingNotification(
    ): Awaitable<void> {
        $events = new EventFake<NotificationEvent>();
        $manager = new ChannelManager(new Container(), $events);
        $driver = new ChannelSpy();
        $response = new \stdClass();
        $driver->response = $response;
        $manager->extend('test', $_ ==> $driver);
        $notifiable = new NotificationChannelManagerTestNotifiable();

        await $manager->send(
            $notifiable,
            new NotificationChannelManagerWithAfterSendingMethodNotification(),
        );

        self::assertSame(
            $notifiable,
            NotificationChannelManagerWithAfterSendingMethodNotification::$afterSendingNotifiable,
        );
        self::assertSame(
            'test',
            NotificationChannelManagerWithAfterSendingMethodNotification::$afterSendingChannel,
        );
        self::assertSame(
            $response,
            NotificationChannelManagerWithAfterSendingMethodNotification::$afterSendingResponse,
        );
        self::assertCount(1, $events->dispatched<NotificationSending>());
        self::assertCount(1, $events->dispatched<NotificationSent>());
    }

    public function testConditionableTraitMethods(): void {
        $manager = new ChannelManager(new Container());

        self::assertSame('mail', $manager->deliversVia());
        $manager->when(true, ($manager, $_) ==> {
            $manager->deliverVia('slack');
        });
        self::assertSame('slack', $manager->deliversVia());
        $manager->unless(false, ($manager, $_) ==> {
            $manager->deliverVia('database');
        });
        self::assertSame('database', $manager->deliversVia());
    }
}

// Port of tests/Notifications/Fixtures/ChannelSpy.php.
final class ChannelSpy implements NotificationChannel {
    public vec<(NotifiableEntity, Notification)> $sent = vec[];
    public mixed $response = null;
    public ?\Throwable $exception = null;

    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $this->sent[] = tuple($notifiable, $notification);
        $exception = $this->exception;
        if ($exception is nonnull) throw $exception;
        return $this->response;
    }
}

final class FailingChannel implements NotificationChannel {
    public function __construct(
        private Dispatcher<NotificationEvent> $events,
    ) {}

    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        await $this->events->dispatch(
            new NotificationFailed($notifiable, $notification, 'test'),
        );
        throw new \Exception();
    }
}

final class CountingChannel implements NotificationChannel {
    private int $count = 0;

    public async function send(
        NotifiableEntity $_notifiable,
        Notification $_notification,
    ): Awaitable<mixed> {
        if ($this->count > 1) throw new \Exception();
        $this->count++;
        return null;
    }
}

final class NotificationChannelManagerTestNotifiable
    implements NotifiableEntity {
    use \Illuminate\Notifications\RoutesNotifications;
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] The fixtures below extend it. */
class NotificationChannelManagerTestNotification extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['test'];
    }
}

final class NotificationChannelManagerTestNotificationWithTwoChannels
    extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['test', 'test2'];
    }
}

final class NotificationChannelManagerTestCancelledNotification
    extends NotificationChannelManagerTestNotification {
    <<__Override>>
    public function shouldSend(
        NotifiableEntity $_notifiable,
        string $_channel,
    ): bool {
        return false;
    }
}

final class NotificationChannelManagerTestNotCancelledNotification
    extends NotificationChannelManagerTestNotification {
    <<__Override>>
    public function shouldSend(
        NotifiableEntity $_notifiable,
        string $_channel,
    ): bool {
        return true;
    }
}

final class NotificationChannelManagerTestQueuedNotification
    extends NotificationChannelManagerTestNotification
    implements \Illuminate\Contracts\Queue\ShouldQueue {}

final class NotificationChannelManagerWithAfterSendingMethodNotification
    extends NotificationChannelManagerTestNotification {
    public static ?NotifiableEntity $afterSendingNotifiable = null;
    public static ?string $afterSendingChannel = null;
    public static mixed $afterSendingResponse = null;

    <<__Override>>
    public function afterSending(
        NotifiableEntity $notifiable,
        string $channel,
        mixed $response,
    ): void {
        self::$afterSendingNotifiable = $notifiable;
        self::$afterSendingChannel = $channel;
        self::$afterSendingResponse = $response;
    }
}

<<__EntryPoint>>
async function laravel_notifications_channel_manager_test(): Awaitable<void> {
    await (new NotificationChannelManagerTest())->run();
}
