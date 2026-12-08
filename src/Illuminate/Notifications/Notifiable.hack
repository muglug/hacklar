namespace Illuminate\Notifications;

/**
 * Laravel's Notifiable: RoutesNotifications with HasDatabaseNotifications'
 * database route.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait Notifiable {
    use HasDatabaseNotifications;
    use RoutesNotifications;
}
