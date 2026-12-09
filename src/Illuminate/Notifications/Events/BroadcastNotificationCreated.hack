namespace Illuminate\Notifications\Events;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Broadcasting\{Channel, PrivateChannel};
use type Illuminate\Notifications\{AnonymousNotifiable, Notification};

/**
 * Laravel's broadcast notification event. Laravel uses Queueable; the
 * connection and queue here are the queue route of the broadcast job.
 */
final class BroadcastNotificationCreated
    implements
        \Illuminate\Contracts\Broadcasting\ShouldBroadcast,
        \HackCompat\Broadcasting\HasBroadcastName,
        \HackCompat\Broadcasting\HasBroadcastPayload,
        \HackCompat\Broadcasting\HasBroadcastQueue {
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Queue\SerializesModels;

    // Create a new event instance.
    public function __construct(
        public \HackCompat\Notifications\NotifiableEntity $notifiable,
        public Notification $notification,
        public dict<string, mixed> $data = dict[],
    ) {}

    // Get the channels the event should broadcast on.
    public function broadcastOn(): vec<Channel> {
        $notifiable = $this->notifiable;
        $route = $notifiable is AnonymousNotifiable
            ? $notifiable->routeNotificationFor('broadcast')
            : null;
        if ($route is nonnull) {
            $channels = Vec\map(
                $route is vec<_> ? $route : vec[$route],
                $channel ==> $channel is Channel
                    ? $channel
                    : new Channel((string)($channel as arraykey)),
            );
        } else {
            $channels = $this->notification->broadcastOn();
        }
        if ($channels !== vec[]) return $channels;
        return Vec\map(
            $this->channelName(),
            $channel ==> new PrivateChannel($channel),
        );
    }

    // Get the broadcast channel name for the event.
    protected function channelName(): vec<string> {
        $notifiable = $this->notifiable;
        if (
            $notifiable
                is \HackCompat\Notifications\ReceivesBroadcastNotifications
        )
            return $notifiable->receivesBroadcastNotificationsOn(
                $this->notification,
            );
        $class = Str\replace(\get_class($notifiable), '\\', '.');
        $key = $notifiable is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>
            ? $notifiable->getKey()
            : (
                $notifiable is AnonymousNotifiable
                    ? $notifiable->getKey()
                    : null
            );
        return vec[$class.'.'.($key is arraykey ? (string)$key : '')];
    }

    // Get the data that should be sent with the broadcasted event.
    public function broadcastWith(): dict<string, mixed> {
        $payload = $this->notification->broadcastWith();
        if ($payload is nonnull) return $payload;
        $data = $this->data;
        $data['id'] = $this->notification->id;
        $data['type'] = $this->broadcastType();
        return $data;
    }

    // Get the type of the notification being broadcast.
    public function broadcastType(): string {
        return $this->notification->broadcastType();
    }

    // Get the event name of the notification being broadcast.
    public function broadcastAs(): string {
        return $this->notification->broadcastAs();
    }

    public function broadcastQueue(): ?string {
        return $this->queue;
    }

    public function broadcastQueueConnection(): ?string {
        return $this->connection;
    }
}
