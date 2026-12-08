namespace Illuminate\Notifications\Events;

final class NotificationSent {
    // Create a new event instance.
    public function __construct(
        public \HackCompat\Notifications\NotifiableEntity $notifiable,
        public \Illuminate\Notifications\Notification $notification,
        public string $channel,
        public mixed $response = null,
    ) {}
}
