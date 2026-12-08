namespace Illuminate\Notifications\Channels;

use namespace HH\Lib\Dict;
use type HackCompat\Notifications\{
    DatabaseNotificationPayload,
    DatabaseNotificationStore,
    NotifiableEntity,
};
use type Illuminate\Notifications\Notification;

/**
 * Laravel's database channel. The notifiable's database route is a
 * HackCompat\Notifications\DatabaseNotificationStore (Laravel's
 * notifications() relation): HasDatabaseNotifications routes a model to its
 * rows in the notifications table.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's channel. */
class DatabaseChannel implements \HackCompat\Notifications\NotificationChannel {
    // Send the given notification.
    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $route = $notifiable->routeNotificationFor('database', $notification);
        if (!($route is DatabaseNotificationStore))
            throw new \RuntimeException(
                'Notifiable has no database notification route.',
            );
        return await $route->create(
            $this->buildPayload($notifiable, $notification),
        );
    }

    // Build an array payload for the DatabaseNotification Model.
    protected function buildPayload(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): DatabaseNotificationPayload {
        return shape(
            'id' => $notification->id ?? '',
            'type' => $notification->databaseType($notifiable),
            'data' => $this->getData($notifiable, $notification),
            'read_at' => $notification->initialDatabaseReadAtValue($notifiable),
        );
    }

    // Get the data for the notification.
    protected function getData(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): dict<string, mixed> {
        $data = $notification->toDatabase($notifiable);
        if ($data is \Illuminate\Notifications\Messages\DatabaseMessage)
            return $data->data;
        if ($data is dict<_, _>)
            return Dict\map_keys($data, $key ==> (string)$key);
        $array = $notification->toArray($notifiable);
        if ($array is nonnull) return $array;
        throw new \RuntimeException(
            'Notification is missing toDatabase / toArray method.',
        );
    }
}
