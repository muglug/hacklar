namespace HackCompat\Notifications;

/**
 * Laravel's optional receivesBroadcastNotificationsOn(): the private
 * channel name(s) a notifiable's broadcast notifications use. Without it,
 * a model's channel is its class name with dots and its key.
 */
interface ReceivesBroadcastNotifications {
    public function receivesBroadcastNotificationsOn(
        \Illuminate\Notifications\Notification $notification,
    ): vec<string>;
}
