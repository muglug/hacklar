namespace Illuminate\Notifications;

/**
 * Laravel's on-demand notifiable. Routes must be JSON-encodable for the
 * notification to be queued.
 */
final class AnonymousNotifiable
    implements \HackCompat\Notifications\NotifiableEntity {
    // All of the notification routing information.
    public dict<string, mixed> $routes = dict[];

    // Add routing information to the target.
    public function route(string $channel, mixed $route): this {
        if ($channel === 'database')
            throw new \InvalidArgumentException(
                'The database channel does not support on-demand notifications.',
            );
        $this->routes[$channel] = $route;
        return $this;
    }

    // Send the given notification.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function notify(
        Notification $notification,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void> {
        await \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Contracts\Notifications\Dispatcher>()
            ->send($this, $notification, $transaction);
    }

    // Send the given notification immediately.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function notifyNow(
        Notification $notification,
    ): Awaitable<void> {
        await \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Contracts\Notifications\Dispatcher>()
            ->sendNow($this, $notification);
    }

    // Get the notification routing information for the given driver.
    public function routeNotificationFor(
        string $driver,
        ?Notification $_notification = null,
    ): mixed {
        return $this->routes[$driver] ?? null;
    }

    // Get the value of the notifiable's primary key.
    public function getKey(): mixed {
        return null;
    }
}
