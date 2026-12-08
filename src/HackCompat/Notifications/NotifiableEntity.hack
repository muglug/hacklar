namespace HackCompat\Notifications;

/**
 * What notifications are sent to. Laravel calls routeNotificationFor() on
 * any object; Hack types it with this interface, which the RoutesNotifications
 * trait (and so Notifiable) and AnonymousNotifiable implement.
 */
interface NotifiableEntity {
    // Get the notification routing information for the given driver.
    public function routeNotificationFor(
        string $driver,
        ?\Illuminate\Notifications\Notification $notification = null,
    ): mixed;
}
