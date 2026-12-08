namespace Hacklar\Test\Laravel\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\{
    DatabaseNotificationPayload,
    DatabaseNotificationStore,
    NotifiableEntity,
};
use type Illuminate\Notifications\Channels\DatabaseChannel;
use type Illuminate\Notifications\Messages\DatabaseMessage;
use type Illuminate\Notifications\Notification;

/**
 * Port of laravel/framework tests/Notifications/NotificationDatabaseChannelTest.php.
 *
 * Hack differences:
 * - The notifiable's database route is a recording
 *   DatabaseNotificationStore in place of the HasMany double; the tests
 *   check the payload passed to create().
 * - Notification IDs are strings ('1'), and initialDatabaseReadAtValue()
 *   returns a timestamp string in place of a Carbon instance.
 * Nothing is left out.
 */
final class NotificationDatabaseChannelTest extends TestCase {
    public async function testDatabaseChannelCreatesDatabaseRecordWithProperData(
    ): Awaitable<void> {
        $notification = new NotificationDatabaseChannelTestNotification();
        $notification->id = '1';
        $notifiable = new DatabaseChannelTestNotifiable();

        await (new DatabaseChannel())->send($notifiable, $notification);

        self::assertEquals(
            vec[shape(
                'id' => '1',
                'type' => \get_class($notification),
                'data' => dict['invoice_id' => 1],
                'read_at' => null,
            )],
            $notifiable->store->created,
        );
    }

    public async function testCorrectPayloadIsSentToDatabase(
    ): Awaitable<void> {
        $notification = new NotificationDatabaseChannelTestNotification();
        $notification->id = '1';
        $notifiable = new DatabaseChannelTestNotifiable();

        await (new ExtendedDatabaseChannel())->send($notifiable, $notification);

        self::assertEquals(
            vec[shape(
                'id' => '1',
                'type' => \get_class($notification),
                'data' => dict['invoice_id' => 1],
                'read_at' => null,
                'something' => 'else',
            )],
            $notifiable->store->created,
        );
    }

    public async function testCustomizeTypeIsSentToDatabase(): Awaitable<void> {
        $notification =
            new NotificationDatabaseChannelCustomizeTypeTestNotification();
        $notification->id = '1';
        $notifiable = new DatabaseChannelTestNotifiable();

        await (new ExtendedDatabaseChannel())->send($notifiable, $notification);

        self::assertEquals(
            vec[shape(
                'id' => '1',
                'type' => 'MONTHLY',
                'data' => dict['invoice_id' => 1],
                'read_at' => '2026-01-01 00:00:00',
                'something' => 'else',
            )],
            $notifiable->store->created,
        );
    }
}

final class RecordingNotificationStore implements DatabaseNotificationStore {
    public vec<DatabaseNotificationPayload> $created = vec[];

    public async function create(
        DatabaseNotificationPayload $payload,
    ): Awaitable<mixed> {
        $this->created[] = $payload;
        return null;
    }
}

final class DatabaseChannelTestNotifiable implements NotifiableEntity {
    public RecordingNotificationStore $store;

    public function __construct() {
        $this->store = new RecordingNotificationStore();
    }

    public function routeNotificationFor(
        string $driver,
        ?Notification $_notification = null,
    ): mixed {
        return $driver === 'database' ? $this->store : null;
    }
}

final class NotificationDatabaseChannelTestNotification extends Notification {
    <<__Override>>
    public function toDatabase(NotifiableEntity $_notifiable): mixed {
        return new DatabaseMessage(dict['invoice_id' => 1]);
    }
}

final class NotificationDatabaseChannelCustomizeTypeTestNotification
    extends Notification {
    <<__Override>>
    public function toDatabase(NotifiableEntity $_notifiable): mixed {
        return new DatabaseMessage(dict['invoice_id' => 1]);
    }

    <<__Override>>
    public function databaseType(NotifiableEntity $_notifiable): string {
        return 'MONTHLY';
    }

    <<__Override>>
    public function initialDatabaseReadAtValue(
        NotifiableEntity $_notifiable,
    ): ?string {
        return '2026-01-01 00:00:00';
    }
}

final class ExtendedDatabaseChannel extends DatabaseChannel {
    <<__Override>>
    protected function buildPayload(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): DatabaseNotificationPayload {
        $payload = parent::buildPayload($notifiable, $notification);
        $payload['something'] = 'else';
        return $payload;
    }
}

<<__EntryPoint>>
async function laravel_notifications_database_channel_test(): Awaitable<void> {
    await (new NotificationDatabaseChannelTest())->run();
}
