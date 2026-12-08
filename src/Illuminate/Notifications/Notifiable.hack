namespace Illuminate\Notifications;

/**
 * Laravel's Notifiable: RoutesNotifications with HasDatabaseNotifications'
 * database route.
 */
trait Notifiable {
    use HasDatabaseNotifications;
    use RoutesNotifications;
}
