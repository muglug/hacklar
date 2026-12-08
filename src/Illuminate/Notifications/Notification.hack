namespace Illuminate\Notifications;

use type HackCompat\Notifications\NotifiableEntity;

/**
 * Laravel's base notification. Laravel finds the optional methods below
 * (via, toMail, toDatabase, toBroadcast, toArray, shouldSend, afterSending,
 * failed, databaseType, initialDatabaseReadAtValue, broadcastWith, broadcastType,
 * broadcastAs, viaConnections, viaQueues and withDelay) with method_exists;
 * here they are overridable methods with defaults that behave as if the
 * method were missing (to* return null). The base also uses Queueable, as
 * Laravel's generated notifications do, and its connection, queue and
 * delay apply when the notification is queued. Locales are recorded but
 * not applied. It uses SerializesModels as upstream does, but queued
 * notifications are rebuilt through HackCompat\Notifications\
 * QueuedNotifications; a codec may restore models with the trait's
 * helpers and the model's jobModel().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's notification. */
class Notification {
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Queue\SerializesModels;

    // The unique identifier for the notification.
    public ?string $id = null;

    // The locale to be used when sending the notification.
    public ?string $locale = null;

    // Get the channels the event should broadcast on.
    public function broadcastOn(): vec<\Illuminate\Broadcasting\Channel> {
        return vec[];
    }

    // Set the locale to send this notification in.
    public function locale(string $locale): this {
        $this->locale = $locale;
        return $this;
    }

    // The channels the notification is sent on.
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec[];
    }

    // The mail message: a Messages\MailMessage or a Mailable.
    public function toMail(NotifiableEntity $_notifiable): mixed {
        return null;
    }

    // The database data: a dict or a Messages\DatabaseMessage.
    public function toDatabase(NotifiableEntity $_notifiable): mixed {
        return null;
    }

    // The broadcast data: a dict or a Messages\BroadcastMessage.
    public function toBroadcast(NotifiableEntity $_notifiable): mixed {
        return null;
    }

    // The array form, used when toDatabase() or toBroadcast() is missing.
    public function toArray(
        NotifiableEntity $_notifiable,
    ): ?dict<string, mixed> {
        return null;
    }

    // Whether the notification is sent to the notifiable on the channel.
    public function shouldSend(
        NotifiableEntity $_notifiable,
        string $_channel,
    ): bool {
        return true;
    }

    // Called after the channel sent the notification.
    public function afterSending(
        NotifiableEntity $_notifiable,
        string $_channel,
        mixed $_response,
    ): void {}

    // Called when the queued notification job fails.
    public function failed(\Throwable $_e): void {}

    // The type the database channel stores.
    public function databaseType(NotifiableEntity $_notifiable): string {
        return nameof static;
    }

    // The read_at value the database channel stores.
    public function initialDatabaseReadAtValue(
        NotifiableEntity $_notifiable,
    ): ?string {
        return null;
    }

    // The broadcast payload, in place of the data, id and type.
    public function broadcastWith(): ?dict<string, mixed> {
        return null;
    }

    // The type of the broadcast notification.
    public function broadcastType(): string {
        return nameof static;
    }

    // The event name of the broadcast notification.
    public function broadcastAs(): string {
        return nameof Events\BroadcastNotificationCreated;
    }

    // The queue connection for each channel.
    public function viaConnections(): dict<string, string> {
        return dict[];
    }

    // The queue for each channel.
    public function viaQueues(): dict<string, string> {
        return dict[];
    }

    // The delay in seconds for the notifiable and channel.
    public function withDelay(
        NotifiableEntity $_notifiable,
        string $_channel,
    ): ?int {
        return null;
    }
}
