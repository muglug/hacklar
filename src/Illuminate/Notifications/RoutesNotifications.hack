namespace Illuminate\Notifications;

use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Contracts\Notifications\Dispatcher;

/**
 * Laravel's RoutesNotifications. Laravel calls routeNotificationFor{Driver}
 * methods found by name and reads $this->email for mail; Hack classes
 * override routeNotificationForMail(), routeNotificationForDatabase() (see
 * HasDatabaseNotifications) or routeNotificationFor() itself. notify() and
 * notifyNow() send through the container's notification dispatcher.
 */
trait RoutesNotifications implements NotifiableEntity {
    // Send the given notification.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function notify(
        Notification $instance,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void> {
        await \Illuminate\Container\Container::getInstance()
            ->get<Dispatcher>()
            ->send($this, $instance, $transaction);
    }

    // Send the given notification immediately.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function notifyNow(
        Notification $instance,
        ?vec<string> $channels = null,
    ): Awaitable<void> {
        await \Illuminate\Container\Container::getInstance()
            ->get<Dispatcher>()
            ->sendNow($this, $instance, $channels);
    }

    // Get the notification routing information for the given driver.
    public function routeNotificationFor(
        string $driver,
        ?Notification $notification = null,
    ): mixed {
        switch ($driver) {
            case 'database':
                return $this
                    is \HackCompat\Notifications\RoutesDatabaseNotifications
                    ? $this->routeNotificationForDatabase($notification)
                    : null;
            case 'mail':
                return $this->routeNotificationForMail($notification);
            default:
                return null;
        }
    }

    // The mail route: an address, a list of them or [address => name].
    public function routeNotificationForMail(
        ?Notification $_notification,
    ): mixed {
        return null;
    }

}
