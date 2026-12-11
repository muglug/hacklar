namespace Illuminate\Notifications;

use type HackCompat\Notifications\{NotificationChannel, QueuedNotifications};
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Notifications\Notifiables;

type NotificationChannelCreator = (function(Container): NotificationChannel);

/**
 * Laravel's notification channel manager. Hack differences:
 * - It is not a Support\Manager subclass: drivers are the built-in mail,
 *   database and broadcast channels and the creators registered with
 *   extend(). Laravel also builds a channel from a class name in via(); Hack
 *   cannot construct a class by name, so register custom channels with
 *   extend('name', $container ==> new SmsChannel(...)).
 * - The event dispatcher is passed in, since a generic Dispatcher cannot be
 *   resolved from the container by type. The bus is the container's
 *   queueing dispatcher, when bound.
 * - queuedNotifications() is the registry queued notifications are encoded
 *   and rebuilt with (see SendQueuedNotifications).
 * - Macros and queue routes are not ported.
 */
final class ChannelManager
    implements
        \Illuminate\Contracts\Notifications\Dispatcher,
        \Illuminate\Contracts\Notifications\Factory {
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Support\Queue\Concerns\ResolvesQueueRoutes;

    // The resolved notification sender instance.
    protected ?NotificationSender $notificationSender = null;

    // The default channel used to deliver messages.
    protected string $defaultChannel = 'mail';

    // The locale used when sending notifications.
    protected ?string $locale = null;

    private dict<string, NotificationChannel> $drivers = dict[];
    private dict<string, NotificationChannelCreator> $customCreators = dict[];
    private QueuedNotifications $queued;
    private \Illuminate\Events\Dispatcher<NotificationEvent> $events;

    public function __construct(
        protected Container $container,
        ?\Illuminate\Events\Dispatcher<NotificationEvent> $events = null,
    ) {
        $this->events =
            $events ?? new \Illuminate\Events\Dispatcher($container);
        $this->queued = new QueuedNotifications();
    }

    // Send the given notification to the given notifiable entities.
    public async function send(
        Notifiables $notifiables,
        Notification $notification,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void> {
        await $this->resolveNotificationSender()
            ->send($notifiables, $notification, $transaction);
    }

    // Send the given notification immediately.
    public async function sendNow(
        Notifiables $notifiables,
        Notification $notification,
        ?vec<string> $channels = null,
    ): Awaitable<void> {
        await $this->resolveNotificationSender()
            ->sendNow($notifiables, $notification, $channels);
    }

    // Get a channel instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function channel(?string $name = null): NotificationChannel {
        return $this->driver($name);
    }

    // Get a driver instance.
    public function driver(?string $driver = null): NotificationChannel {
        $driver ??= $this->getDefaultDriver();
        $channel = $this->drivers[$driver] ?? null;
        if ($channel is nonnull) return $channel;
        $channel = $this->createDriver($driver);
        $this->drivers[$driver] = $channel;
        return $channel;
    }

    // Create a new driver instance.
    protected function createDriver(string $driver): NotificationChannel {
        $creator = $this->customCreators[$driver] ?? null;
        if ($creator is nonnull) return $creator($this->container);
        switch ($driver) {
            case 'database':
                return $this->createDatabaseDriver();
            case 'broadcast':
                return $this->createBroadcastDriver();
            case 'mail':
                return $this->createMailDriver();
            default:
                throw new \InvalidArgumentException(
                    'Driver ['.$driver.'] not supported.',
                );
        }
    }

    // Create an instance of the database driver.
    protected function createDatabaseDriver(): NotificationChannel {
        return new Channels\DatabaseChannel();
    }

    // Create an instance of the broadcast driver.
    protected function createBroadcastDriver(): NotificationChannel {
        return new Channels\BroadcastChannel(
            new \Illuminate\Events\Dispatcher($this->container),
        );
    }

    // Create an instance of the mail driver.
    protected function createMailDriver(): NotificationChannel {
        return new Channels\MailChannel(
            $this->container->get<\Illuminate\Contracts\Mail\Factory>(),
        );
    }

    // Register a custom driver creator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function extend(
        string $driver,
        NotificationChannelCreator $callback,
    ): this {
        $this->customCreators[$driver] = $callback;
        unset($this->drivers[$driver]);
        return $this;
    }

    // Get all of the created drivers.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDrivers(): dict<string, NotificationChannel> {
        return $this->drivers;
    }

    // Forget all of the resolved driver instances.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forgetDrivers(): this {
        $this->drivers = dict[];
        return $this;
    }

    // Get the container instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getContainer(): Container {
        return $this->container;
    }

    // Resolve the NotificationSender instance.
    protected function resolveNotificationSender(): NotificationSender {
        $sender = $this->notificationSender;
        if ($sender is null) {
            $sender = new NotificationSender(
                $this,
                $this->container
                    ->bound<\Illuminate\Contracts\Bus\QueueingDispatcher>()
                    ? $this->container
                        ->get<\Illuminate\Contracts\Bus\QueueingDispatcher>()
                    : null,
                $this->events,
            );
            $this->notificationSender = $sender;
        }
        $sender->locale($this->locale);
        $this->locale = null;
        return $sender;
    }

    // Get the default channel driver name.
    public function getDefaultDriver(): string {
        return $this->defaultChannel;
    }

    // Get the default channel driver name.
    public function deliversVia(): string {
        return $this->getDefaultDriver();
    }

    // Set the default channel driver name.
    public function deliverVia(string $channel): void {
        $this->defaultChannel = $channel;
    }

    // Set the locale of notifications.
    public function locale(string $locale): this {
        $this->locale = $locale;
        return $this;
    }

    // Hack-only: the registry queued notifications are rebuilt with.
    public function queuedNotifications(): QueuedNotifications {
        return $this->queued;
    }

    // Hack-only: the dispatcher of the notification events.
    private function events(
    ): \Illuminate\Events\Dispatcher<NotificationEvent> {
        return $this->events;
    }
}
