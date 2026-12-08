namespace Illuminate\Notifications\Events;

final class NotificationSkipped {
    // Create a new event instance.
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \HackCompat\Notifications\NotifiableEntity $notifiable,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Notifications\Notification $notification,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public string $channel,
    ) {}
}
