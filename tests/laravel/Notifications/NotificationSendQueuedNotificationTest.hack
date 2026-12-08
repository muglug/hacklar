namespace Hacklar\Test\Laravel\Notifications;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\QueuedNotifications;
use type Illuminate\Notifications\{
    AnonymousNotifiable,
    ChannelManager,
    Notification,
    SendQueuedNotifications,
};

/**
 * Port of laravel/framework tests/Notifications/NotificationSendQueuedNotificationTest.php.
 *
 * Hack differences:
 * - testNotificationsCanBeSent runs handle() against a ChannelManager with
 *   a recording channel in place of the manager double.
 * - Laravel serializes the job; here the job's payload carries each
 *   notifiable's class and the data its codec in the QueuedNotifications
 *   registry produced (AnonymousNotifiable's routes are built in), so the
 *   serialization tests decode the payload.
 *
 * Left out:
 * - testSerializationOfNotifiableModel: models are queued through a
 *   registered codec, not a ModelIdentifier.
 * - testNotificationCanSetMaxExceptions sets the MaxExceptions attribute
 *   where Laravel's anonymous notification sets a $maxExceptions property,
 *   and testNotificationRespectsCountCrashesAsExceptions leaves out the
 *   property case: a Hack job cannot read a notification property by name.
 */
final class NotificationSendQueuedNotificationTest extends TestCase {
    public async function testNotificationsCanBeSent(): Awaitable<void> {
        $notification = new TestNotification();
        $notifiable = (new AnonymousNotifiable())->route('test', 'notifiables');
        $job = new SendQueuedNotifications($notifiable, $notification);
        $manager = new ChannelManager(new \Illuminate\Container\Container());
        $channel = new RecordingChannel();
        $manager->extend('test', $_ ==> $channel);

        await $job->handle($manager);

        self::assertCount(1, $channel->sent);
        self::assertSame($notifiable, $channel->sent[0][0]);
        self::assertInstanceOf(TestNotification::class, $channel->sent[0][1]);
        self::assertNull($job->channels);
    }

    public async function testSerializationOfNormalNotifiable(
    ): Awaitable<void> {
        $registry = (new QueuedNotifications())->notification<TestNotification>(
            $_ ==> null,
            $_ ==> new TestNotification(),
        );
        $notifiable = (new AnonymousNotifiable())->route('mail', 'a@b.test');
        $job = new SendQueuedNotifications($notifiable, new TestNotification());

        $command = $job->toQueuedCommand($registry);
        $payload = (
            new \Hacklar\QueuedDelivery(
                SendQueuedNotifications::JOB,
                () ==> \Illuminate\Container\Container::getInstance()
                    ->get<\Illuminate\Encryption\Encrypter>(),
            )
        )->open($command->entry['payload'])['payload'];
        $restored =
            await SendQueuedNotifications::fromPayload($payload, $registry);

        self::assertStringContainsString(
            '"class":"Illuminate\\\\Notifications\\\\AnonymousNotifiable"',
            $payload,
        );
        $first = $restored->notifiables[0];
        self::assertInstanceOf(AnonymousNotifiable::class, $first);
        self::assertSame('a@b.test', $first->routeNotificationFor('mail'));
    }

    public function testNotificationCanSetMaxExceptions(): void {
        $notifiable = new AnonymousNotifiable();
        $job = new SendQueuedNotifications(
            $notifiable,
            new MaxExceptionsNotification(),
        );

        self::assertEquals(23, $job->maxExceptions);
    }

    public function testNotificationRespectsFailOnTimeoutAttribute(): void {
        $job = new SendQueuedNotifications(
            new AnonymousNotifiable(),
            new FailOnTimeoutNotification(),
        );

        self::assertTrue($job->failOnTimeout);
    }

    public function testNotificationRespectsCountCrashesAsExceptions(): void {
        self::assertTrue(
            (
                new SendQueuedNotifications(
                    new AnonymousNotifiable(),
                    new CountCrashesAttributeNotification(),
                )
            )->countCrashesAsExceptions,
        );
        self::assertFalse(
            (
                new SendQueuedNotifications(
                    new AnonymousNotifiable(),
                    new TestNotification(),
                )
            )->countCrashesAsExceptions,
        );
    }

    <<__Override>>
    protected function setUp(): void {
        $container = new \Illuminate\Container\Container();
        $container->instance<\Illuminate\Encryption\Encrypter>(
            new \Illuminate\Encryption\Encrypter(
                Str\repeat('k', 32),
                \Hacklar\Cipher::AES256GCM,
            ),
        );
        \Illuminate\Container\Container::setInstance($container);
    }

    <<__Override>>
    protected function tearDown(): void {
        \Illuminate\Container\Container::setInstance(null);
    }
}

final class TestNotification extends Notification {
    <<__Override>>
    public function via(
        \HackCompat\Notifications\NotifiableEntity $_notifiable,
    ): vec<string> {
        return vec['test'];
    }
}

<<\Illuminate\Queue\Attributes\MaxExceptions(23)>>
final class MaxExceptionsNotification extends Notification {}

<<\Illuminate\Queue\Attributes\FailOnTimeout>>
final class FailOnTimeoutNotification extends Notification {}

<<\Illuminate\Queue\Attributes\CountCrashesAsExceptions>>
final class CountCrashesAttributeNotification extends Notification {}

final class RecordingChannel
    implements \HackCompat\Notifications\NotificationChannel {
    public vec<(\HackCompat\Notifications\NotifiableEntity, Notification)>
        $sent = vec[];

    public async function send(
        \HackCompat\Notifications\NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $this->sent[] = tuple($notifiable, $notification);
        return null;
    }
}

<<__EntryPoint>>
async function laravel_notifications_send_queued_notification_test(
): Awaitable<void> {
    await (new NotificationSendQueuedNotificationTest())->run();
}
