namespace HackCompat\Notifications;

// A notifiable with a database route; HasDatabaseNotifications implements it.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications implement it through HasDatabaseNotifications or directly. */
interface RoutesDatabaseNotifications {
    public function routeNotificationForDatabase(
        ?\Illuminate\Notifications\Notification $notification,
    ): ?DatabaseNotificationStore;
}
