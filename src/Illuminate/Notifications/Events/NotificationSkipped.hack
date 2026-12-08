namespace Illuminate\Notifications\Events;

/**
 * Laravel's NotificationSkipped event. It uses Queueable, as upstream does.
 * It uses SerializesModels as upstream does, for the restoration helpers;
 * HHVM's serialize() does not call __serialize()/__unserialize(), and a
 * Hack model cannot be rebuilt from its class name (see Illuminate\Notifications\SendQueuedNotifications).
 */
final class NotificationSkipped {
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
    ) {}
}
