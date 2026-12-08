namespace Illuminate\Notifications\Events;

final class NotificationFailed {
    // Create a new event instance.
    public function __construct(
        public \HackCompat\Notifications\NotifiableEntity $notifiable,
        public \Illuminate\Notifications\Notification $notification,
        public string $channel,
        public dict<string, mixed> $data = dict[],
    ) {}
}
