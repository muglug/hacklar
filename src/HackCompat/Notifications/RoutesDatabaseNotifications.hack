namespace HackCompat\Notifications;

// A notifiable with a database route; HasDatabaseNotifications implements it.
interface RoutesDatabaseNotifications {
    public function routeNotificationForDatabase(
        ?\Illuminate\Notifications\Notification $notification,
    ): ?DatabaseNotificationStore;
}
