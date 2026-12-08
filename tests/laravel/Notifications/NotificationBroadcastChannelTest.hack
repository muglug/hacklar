namespace Hacklar\Test\Laravel\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Broadcasting\{Channel, PrivateChannel};
use type Illuminate\Notifications\{AnonymousNotifiable, Notification};
use type Illuminate\Notifications\Channels\BroadcastChannel;
use type Illuminate\Notifications\Events\BroadcastNotificationCreated;
use type Illuminate\Notifications\Messages\BroadcastMessage;
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Notifications/NotificationBroadcastChannelTest.php.
 *
 * Hack differences:
 * - The events double is an EventFake typed to BroadcastNotificationCreated,
 *   whose recorded events the tests check.
 * - The notifiable is an AnonymousNotifiable in place of a stdClass, and
 *   notification IDs are strings.
 * - toArray(), toBroadcast() and broadcastWith() take the notifiable
 *   and return dicts.
 * Nothing is left out.
 */
final class NotificationBroadcastChannelTest extends TestCase {
    public async function testDatabaseChannelCreatesDatabaseRecordWithProperData(
    ): Awaitable<void> {
        $notification = new NotificationBroadcastChannelTestNotification();
        $notification->id = '1';
        $events = new EventFake<BroadcastNotificationCreated>();

        await (new BroadcastChannel($events))
            ->send(new AnonymousNotifiable(), $notification);

        self::assertCount(1, $events->recorded());
        self::assertSame(dict['invoice_id' => 1], $events->recorded()[0]->data);
    }

    public function testNotificationIsBroadcastedOnCustomChannels(): void {
        $notification = new CustomChannelsTestNotification();
        $notification->id = '1';
        $notifiable = new AnonymousNotifiable();
        $event = new BroadcastNotificationCreated(
            $notifiable,
            $notification,
            $notification->toArray($notifiable) ?? dict[],
        );

        $channels = $event->broadcastOn();

        self::assertEquals(new PrivateChannel('custom-channel'), $channels[0]);
    }

    public function testNotificationIsBroadcastedWithCustomEventName(): void {
        $notification = new CustomEventNameTestNotification();
        $notification->id = '1';
        $notifiable = new AnonymousNotifiable();
        $event = new BroadcastNotificationCreated(
            $notifiable,
            $notification,
            $notification->toArray($notifiable) ?? dict[],
        );

        self::assertSame('custom.type', $event->broadcastType());
    }

    public function testNotificationIsBroadcastedWithCustomDataType(): void {
        $notification = new CustomEventNameTestNotification();
        $notification->id = '1';
        $notifiable = new AnonymousNotifiable();
        $event = new BroadcastNotificationCreated(
            $notifiable,
            $notification,
            $notification->toArray($notifiable) ?? dict[],
        );

        self::assertSame(
            'custom.type',
            $event->broadcastWith()['type'] ?? null,
        );
    }

    public async function testNotificationIsBroadcastedNow(): Awaitable<void> {
        $notification = new TestNotificationBroadCastedNow();
        $notification->id = '1';
        $events = new EventFake<BroadcastNotificationCreated>();

        await (new BroadcastChannel($events))
            ->send(new AnonymousNotifiable(), $notification);

        self::assertCount(1, $events->recorded());
        self::assertSame('sync', $events->recorded()[0]->connection);
    }

    public function testNotificationIsBroadcastedWithCustomAdditionalPayload(
    ): void {
        $notification = new CustomBroadcastWithTestNotification();
        $notification->id = '1';
        $notifiable = new AnonymousNotifiable();
        $event = new BroadcastNotificationCreated(
            $notifiable,
            $notification,
            $notification->toArray($notifiable) ?? dict[],
        );

        self::assertArrayHasKey('additional', $event->broadcastWith());
    }
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] The fixtures below extend it. */
class NotificationBroadcastChannelTestNotification extends Notification {
    <<__Override>>
    public function toArray(
        NotifiableEntity $_notifiable,
    ): ?dict<string, mixed> {
        return dict['invoice_id' => 1];
    }
}

final class CustomChannelsTestNotification
    extends NotificationBroadcastChannelTestNotification {
    <<__Override>>
    public function broadcastOn(): vec<Channel> {
        return vec[new PrivateChannel('custom-channel')];
    }
}

final class CustomEventNameTestNotification
    extends NotificationBroadcastChannelTestNotification {
    <<__Override>>
    public function broadcastType(): string {
        return 'custom.type';
    }
}

final class TestNotificationBroadCastedNow
    extends NotificationBroadcastChannelTestNotification {
    <<__Override>>
    public function toBroadcast(NotifiableEntity $_notifiable): mixed {
        return (new BroadcastMessage(dict[]))->onConnection('sync');
    }
}

final class CustomBroadcastWithTestNotification
    extends NotificationBroadcastChannelTestNotification {
    <<__Override>>
    public function broadcastWith(): ?dict<string, mixed> {
        return dict['id' => 1, 'type' => 'custom', 'additional' => 'custom'];
    }
}

<<__EntryPoint>>
async function laravel_notifications_broadcast_channel_test(): Awaitable<void> {
    await (new NotificationBroadcastChannelTest())->run();
}
