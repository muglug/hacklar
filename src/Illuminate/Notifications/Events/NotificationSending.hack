namespace Illuminate\Notifications\Events;

/**
 * Laravel's NotificationSending event. It uses Queueable, as upstream does.
 * Upstream's SerializesModels is not ported: HHVM's serialize() does not
 * call __serialize()/__unserialize(), and a Hack model cannot be rebuilt
 * from its class name (see Illuminate\Notifications\SendQueuedNotifications).
 */
final class NotificationSending {
    use \Illuminate\Bus\Queueable;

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
