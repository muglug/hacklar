namespace Illuminate\Notifications\Events;

/**
 * Laravel's NotificationSent event. It uses Queueable, as upstream does.
 * It uses SerializesModels as upstream does, for the restoration helpers;
 * HHVM's serialize() does not call __serialize()/__unserialize(), and a
 * Hack model cannot be rebuilt from its class name (see Illuminate\Notifications\SendQueuedNotifications).
 */
final class NotificationSent {
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Queue\SerializesModels;

    // Create a new event instance.
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \HackCompat\Notifications\NotifiableEntity $notifiable,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Notifications\Notification $notification,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public string $channel,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public mixed $response = null,
    ) {}
}
