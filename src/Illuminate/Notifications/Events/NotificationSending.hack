namespace Illuminate\Notifications\Events;

final class NotificationSending {
    // Create a new event instance.
    public function __construct(
        public \HackCompat\Notifications\NotifiableEntity $notifiable,
        public \Illuminate\Notifications\Notification $notification,
        public string $channel,
    ) {}
}
