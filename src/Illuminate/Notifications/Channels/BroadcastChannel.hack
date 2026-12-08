namespace Illuminate\Notifications\Channels;

use namespace HH\Lib\Dict;
use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Notifications\Events\BroadcastNotificationCreated;
use type Illuminate\Notifications\Messages\BroadcastMessage;
use type Illuminate\Notifications\Notification;

/**
 * Laravel's broadcast channel: it dispatches a BroadcastNotificationCreated
 * event, which the dispatcher broadcasts through the container's
 * broadcasting factory.
 */
final class BroadcastChannel
    implements \HackCompat\Notifications\NotificationChannel {
    // Create a new broadcast channel.
    public function __construct(
        protected \Illuminate\Events\Dispatcher<BroadcastNotificationCreated>
            $events,
    ) {}

    // Send the given notification.
    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $message = $this->getData($notifiable, $notification);
        $event = new BroadcastNotificationCreated(
            $notifiable,
            $notification,
            $message->data,
        );
        $event->onConnection($message->connection)->onQueue($message->queue);
        return await $this->events->dispatch($event);
    }

    // Get the data for the notification; a dict becomes a BroadcastMessage.
    protected function getData(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): BroadcastMessage {
        $data = $notification->toBroadcast($notifiable);
        if ($data is BroadcastMessage) return $data;
        if ($data is dict<_, _>)
            return new BroadcastMessage(
                Dict\map_keys($data, $key ==> (string)$key),
            );
        $array = $notification->toArray($notifiable);
        if ($array is nonnull) return new BroadcastMessage($array);
        throw new \RuntimeException(
            'Notification is missing toBroadcast / toArray method.',
        );
    }
}
