namespace Hacklar\Test\Laravel\Notifications;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\{NotifiableEntity, NotificationChannel};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Bus\{Command, DispatchResult};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Notifications\{
    AnonymousNotifiable,
    ChannelManager,
    Notification,
    NotificationEvent,
    NotificationSender,
    SendQueuedNotifications,
};
use type Illuminate\Notifications\Events\{
    NotificationFailed,
    NotificationSending,
    NotificationSent,
};
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Notifications/NotificationSenderTest.php.
 *
 * Hack differences:
 * - BusFake is a recording queueing dispatcher; each queued notification
 *   is a bus command whose connection and queue the tests read, and whose
 *   encrypted payload they decode back into the SendQueuedNotifications
 *   job (through the QueuedNotifications registry) to read its channels.
 * - via() returns a vec of channel names: Laravel's string via ('mail')
 *   is vec['mail'], and its empty string is vec[].
 * - The manager double whose driver() returns a spy is a manager with
 *   channels registered through extend().
 * - test_notification_failed_sent_without_http_transport_exception throws
 *   the HackCompat mailer TransportException.
 * - DummyNotifiable uses RoutesNotifications: Notifiable also needs a model
 *   for its database notifications.
 *
 * Left out:
 * - test_it_can_send_queued_notifications_through_middleware and
 *   test_it_can_send_queued_multi_channel_notifications_through_different_middleware:
 *   queued notification middleware is not ported.
 * - test_it_can_send_queued_notifications_with_queue_route: queue routes
 *   by notification class are not ported.
 * - test_it_queue_overrides_queue_attribute,
 *   test_it_queue_attribute_is_used_when_on_queue_is_not_called and
 *   test_it_constructor_override_takes_precedence_over_queue_attribute: the
 *   Queue attribute is not read; onQueue() and the queue property are.
 */
final class NotificationSenderTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function test_it_can_send_queued_notifications_with_a_string_via(
    ): Awaitable<void> {
        $manager = self::manager();
        $bus = new RecordingBus();
        $sender = new NotificationSender($manager, $bus, new Dispatcher());

        await $sender->send(
            new DummyNotifiable(),
            new DummyQueuedNotificationWithStringVia(),
        );

        self::assertCount(1, $bus->commands);
        self::assertSame(
            SendQueuedNotifications::JOB,
            $bus->commands[0]->entry['name'],
        );
    }

    public async function test_it_can_send_queued_notifications_with_an_array_via(
    ): Awaitable<void> {
        $manager = self::manager();
        $bus = new RecordingBus();
        $sender = new NotificationSender($manager, $bus, new Dispatcher());

        await $sender->send(
            new DummyNotifiable(),
            new DummyQueuedNotificationWithArrayVia(),
        );

        self::assertSame(
            vec[
                tuple('redis', 'dummy', vec['mail']),
                tuple('redis', 'dummy', vec['database']),
            ],
            await self::dispatched($manager, $bus),
        );
    }

    public async function test_it_can_send_notifications_with_an_empty_string_via(
    ): Awaitable<void> {
        $bus = new RecordingBus();
        $sender =
            new NotificationSender(self::manager(), $bus, new Dispatcher());

        await $sender->sendNow(
            new AnonymousNotifiable(),
            new DummyNotificationWithEmptyStringVia(),
        );

        self::assertCount(0, $bus->commands);
    }

    public async function test_it_cannot_send_notifications_via_database_for_anonymous_notifiables(
    ): Awaitable<void> {
        $manager = self::manager();
        $driver = new SenderChannelSpy();
        $manager->extend('database', $_ ==> $driver);
        $bus = new RecordingBus();
        $sender = new NotificationSender($manager, $bus, new Dispatcher());

        await $sender->sendNow(
            new AnonymousNotifiable(),
            new DummyNotificationWithDatabaseVia(),
        );

        self::assertCount(0, $bus->commands);
        self::assertCount(0, $driver->sent);
    }

    public async function test_it_can_send_queued_with_via_connections_notifications(
    ): Awaitable<void> {
        $manager = self::manager();
        $bus = new RecordingBus();
        $sender = new NotificationSender($manager, $bus, new Dispatcher());

        await $sender->send(
            new AnonymousNotifiable(),
            new DummyNotificationWithViaConnections(),
        );

        self::assertSame(
            vec[
                tuple('redis', 'dummy', vec['mail']),
                tuple('sync', 'dummy', vec['database']),
            ],
            await self::dispatched($manager, $bus),
        );
    }

    public async function test_it_can_send_queued_with_via_queues_notifications(
    ): Awaitable<void> {
        $manager = self::manager();
        $bus = new RecordingBus();
        $sender = new NotificationSender($manager, $bus, new Dispatcher());

        await $sender->send(
            new AnonymousNotifiable(),
            new DummyNotificationWithViaQueues(),
        );

        self::assertSame(
            vec[
                tuple('redis', 'admin_notifications', vec['mail']),
                tuple('redis', 'dummy', vec['database']),
            ],
            await self::dispatched($manager, $bus),
        );
    }

    public async function test_notification_failed_sent_without_http_transport_exception(
    ): Awaitable<void> {
        $manager = self::manager();
        $driver = new SenderChannelSpy();
        $driver->exception =
            new \HackCompat\Mailer\Exception\TransportException(
                'Transport error',
            );
        $manager->extend('mail', $_ ==> $driver);
        $events = new Dispatcher<NotificationEvent>();
        $failed = new \HH\Lib\Ref<?NotificationFailed>(null);
        $events->listen(async $event ==> {
            if ($event is NotificationFailed) $failed->value = $event;
        });
        $sender = new NotificationSender($manager, new RecordingBus(), $events);

        await self::assertThrowsAsync(
            \HackCompat\Mailer\Exception\TransportException::class,
            () ==> $sender->sendNow(
                new AnonymousNotifiable(),
                new DummyNotificationWithViaConnections(),
                vec['mail'],
            ),
        );

        self::assertInstanceOf(
            \HackCompat\Mailer\Exception\TransportException::class,
            $failed->value?->data['exception'] ?? null,
        );
    }

    public async function test_notification_failed_is_dispatched_after_a_channel_dispatched_it_without_throwing(
    ): Awaitable<void> {
        $manager = self::manager();
        $events = new Dispatcher<NotificationEvent>();
        $failed = new \HH\Lib\Ref(vec[]);
        $events->listen(async $event ==> {
            if ($event is NotificationFailed)
                $failed->value[] = $event->channel;
        });
        $manager->extend('push', $_ ==> new PushChannel($events));
        $sms = new SenderChannelSpy();
        $sms->exception = new \RuntimeException('SMS gateway down');
        $manager->extend('sms', $_ ==> $sms);
        $sender = new NotificationSender($manager, new RecordingBus(), $events);

        await $sender->sendNow(
            new AnonymousNotifiable(),
            new DummyNotificationWithViaConnections(),
            vec['push'],
        );
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $sender->sendNow(
                new AnonymousNotifiable(),
                new DummyNotificationWithViaConnections(),
                vec['sms'],
            ),
        );

        self::assertSame(vec['push', 'sms'], $failed->value);
    }

    public async function test_it_preserves_notification_state_mutated_in_via_method(
    ): Awaitable<void> {
        $manager = self::manager();
        $driver = new SenderChannelSpy();
        $manager->extend('mail', $_ ==> $driver);
        $events = new EventFake<NotificationEvent>();
        $sender = new NotificationSender($manager, new RecordingBus(), $events);

        await $sender->sendNow(
            new AnonymousNotifiable(),
            new DummyNotificationWithViaMutation(),
        );

        $sent = $driver->sent[0][1];
        self::assertSame(
            'default',
            $sent is DummyNotificationWithViaMutation
                ? $sent->channelData
                : null,
        );
        self::assertCount(1, $events->dispatched<NotificationSending>());
        self::assertCount(1, $events->dispatched<NotificationSent>());
    }

    private static function manager(): ChannelManager {
        $container = new Container();
        $container->instance<\Illuminate\Encryption\Encrypter>(
            new \Illuminate\Encryption\Encrypter(
                Str\repeat('k', 32),
                \Hacklar\Cipher::AES256GCM,
            ),
        );
        Container::setInstance($container);
        $manager = new ChannelManager($container);
        $registry = $manager->queuedNotifications();
        $registry->notifiable<DummyNotifiable>(
            $_ ==> null,
            async $_ ==> new DummyNotifiable(),
        );
        $registry->notification<DummyQueuedNotificationWithStringVia>(
            $_ ==> null,
            $_ ==> new DummyQueuedNotificationWithStringVia(),
        );
        $registry->notification<DummyQueuedNotificationWithArrayVia>(
            $_ ==> null,
            $_ ==> new DummyQueuedNotificationWithArrayVia(),
        );
        $registry->notification<DummyNotificationWithViaConnections>(
            $_ ==> null,
            $_ ==> new DummyNotificationWithViaConnections(),
        );
        $registry->notification<DummyNotificationWithViaQueues>(
            $_ ==> null,
            $_ ==> new DummyNotificationWithViaQueues(),
        );
        return $manager;
    }

    // Each dispatched job's connection, queue and channels.
    private static async function dispatched(
        ChannelManager $manager,
        RecordingBus $bus,
    ): Awaitable<vec<(?string, ?string, ?vec<string>)>> {
        $delivery = new \Hacklar\QueuedDelivery(
            SendQueuedNotifications::JOB,
            () ==> Container::getInstance()
                ->get<\Illuminate\Encryption\Encrypter>(),
        );
        return await Vec\map_async(
            $bus->commands,
            async $command ==> {
                $job = await SendQueuedNotifications::fromPayload(
                    $delivery->open($command->entry['payload'])['payload'],
                    $manager->queuedNotifications(),
                );
                return tuple(
                    $command->connection,
                    $command->queue,
                    $job->channels,
                );
            },
        );
    }
}

// Records the queued commands, in place of BusFake.
final class RecordingBus
    implements \Illuminate\Contracts\Bus\QueueingDispatcher {

    public function chain(
        vec<\Illuminate\Bus\Chainable> $jobs = vec[],
    ): \Illuminate\Foundation\Bus\PendingChain {
        return new \Illuminate\Foundation\Bus\PendingChain(
            \HH\Lib\C\first($jobs),
            \HH\Lib\Vec\drop($jobs, 1),
            $this,
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pipeThrough(
        vec<\HackCompat\Bus\CommandPipe> $_pipes,
    ): this {
        return $this;
    }

    public vec<QueuedCommand> $commands = vec[];

    public async function dispatch<T>(
        Command<T> $command,
    ): Awaitable<DispatchResult<T>> {
        if ($command is QueuedCommand) $this->commands[] = $command;
        return shape();
    }

    public async function dispatchSync<T>(
        Command<T> $_command,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<?T> {
        return null;
    }

    public async function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T> {
        return await $command();
    }

    public async function dispatchAfterResponse<T>(
        Command<T> $_command,
    ): Awaitable<void> {}

    public async function findBatch(
        string $_batchId,
    ): Awaitable<?\Illuminate\Bus\Batch> {
        return null;
    }

    public function batch(
        vec<\Illuminate\Bus\BatchJob> $_jobs,
    ): \Illuminate\Bus\PendingBatch {
        throw new \LogicException('Batches are not recorded.');
    }

    public async function dispatchToQueue(
        QueuedCommand $command,
    ): Awaitable<string> {
        $this->commands[] = $command;
        return (string)C\count($this->commands);
    }
}

final class SenderChannelSpy implements NotificationChannel {
    public vec<(NotifiableEntity, Notification)> $sent = vec[];
    public ?\Throwable $exception = null;

    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $this->sent[] = tuple($notifiable, $notification);
        $exception = $this->exception;
        if ($exception is nonnull) throw $exception;
        return null;
    }
}

final class PushChannel implements NotificationChannel {
    public function __construct(
        private Dispatcher<NotificationEvent> $events,
    ) {}

    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        await $this->events->dispatch(
            new NotificationFailed($notifiable, $notification, 'push'),
        );
        return null;
    }
}

final class DummyQueuedNotificationWithStringVia
    extends Notification
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }
}

final class DummyQueuedNotificationWithArrayVia
    extends Notification
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    public function __construct() {
        $this->connection = 'redis';
        $this->queue = 'dummy';
    }

    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail', 'database'];
    }
}

final class DummyNotificationWithEmptyStringVia extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec[];
    }
}

final class DummyNotificationWithDatabaseVia extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['database'];
    }
}

final class DummyNotificationWithViaConnections
    extends Notification
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    public function __construct() {
        $this->connection = 'redis';
        $this->queue = 'dummy';
    }

    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail', 'database'];
    }

    <<__Override>>
    public function viaConnections(): dict<string, string> {
        return dict['database' => 'sync'];
    }
}

final class DummyNotificationWithViaQueues
    extends Notification
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    public function __construct() {
        $this->connection = 'redis';
        $this->queue = 'dummy';
    }

    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail', 'database'];
    }

    <<__Override>>
    public function viaQueues(): dict<string, string> {
        return dict['mail' => 'admin_notifications'];
    }
}

final class DummyNotificationWithViaMutation extends Notification {
    public ?string $channelData = null;

    <<__Override>>
    public function via(NotifiableEntity $notifiable): vec<string> {
        $route = $notifiable->routeNotificationFor('config');
        $this->channelData = $route is string ? $route : 'default';
        return vec['mail'];
    }
}

final class DummyNotifiable implements NotifiableEntity {
    use \Illuminate\Notifications\RoutesNotifications;
}

<<__EntryPoint>>
async function laravel_notifications_sender_test(): Awaitable<void> {
    await (new NotificationSenderTest())->run();
}
