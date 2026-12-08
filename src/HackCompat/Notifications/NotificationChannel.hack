namespace HackCompat\Notifications;

/**
 * A notification channel driver. Laravel's channels are any object with a
 * send($notifiable, $notification) method; Hack channels implement this
 * interface and return the channel's response.
 */
interface NotificationChannel {
    public function send(
        NotifiableEntity $notifiable,
        \Illuminate\Notifications\Notification $notification,
    ): Awaitable<mixed>;
}
