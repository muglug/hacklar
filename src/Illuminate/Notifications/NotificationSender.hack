namespace Illuminate\Notifications;

use namespace HH\Lib\C;
use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Contracts\Notifications\Notifiables;
use type Illuminate\Notifications\Events\{
    NotificationFailed,
    NotificationSending,
    NotificationSent,
    NotificationSkipped,
};

// The events the notification sender dispatches.
case type NotificationEvent = NotificationSending
    | NotificationSent
    | NotificationFailed
    | NotificationSkipped;

/**
 * Laravel's notification sender. Hack differences:
 * - Sending is asynchronous; the bus is the queueing dispatcher, needed
 *   only for ShouldQueue notifications, and send() takes a transaction
 *   that queued notifications wait for (they are pushed once it commits).
 * - The preferred locale is applied around sending with
 *   withLocaleAsync() (Localizable's withLocale() for async work).
 * - A queued notification is one SendQueuedNotifications job per notifiable
 *   and channel, rebuilt on the worker through the ChannelManager's
 *   QueuedNotifications registry. Message groups, deduplicators and
 *   middleware are not ported; connection, queue and delay come from
 *   viaConnections(), viaQueues(), withDelay() and the notification's
 *   Queueable properties.
 */
final class NotificationSender {
    use \Illuminate\Support\Traits\Localizable;

    // Indicates whether a NotificationFailed event has been dispatched.
    protected bool $failedEventWasDispatched = false;

    // Create a new notification sender instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        protected ChannelManager $manager,
        protected ?\Illuminate\Contracts\Bus\QueueingDispatcher $bus,
        protected \Illuminate\Events\Dispatcher<NotificationEvent> $events,
        protected ?string $locale = null,
    ) {
        $this->events->listen(async $event ==> {
            if ($event is NotificationFailed)
                $this->failedEventWasDispatched = true;
        });
    }

    // Send the given notification to the given notifiable entities.
    public async function send(
        Notifiables $notifiables,
        Notification $notification,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void> {
        if ($notification is \Illuminate\Contracts\Queue\ShouldQueue) {
            await $this->queueNotification(
                $notifiables,
                $notification,
                $transaction,
            );
            return;
        }
        await $this->sendNow($notifiables, $notification);
    }

    // Send the given notification immediately.
    public async function sendNow(
        Notifiables $notifiables,
        Notification $notification,
        ?vec<string> $channels = null,
    ): Awaitable<void> {
        $original = clone $notification;
        foreach ($this->formatNotifiables($notifiables) as $notifiable) {
            $viaChannels = $channels is nonnull && !C\is_empty($channels)
                ? $channels
                : $original->via($notifiable);
            if (C\is_empty($viaChannels)) continue;
            await $this->withLocaleAsync(
                $this->preferredLocale($notifiable, $notification),
                async () ==> {
                    $notificationId = \Illuminate\Support\Str::uuid();
                    foreach ($viaChannels as $channel) {
                        if (
                            !(
                                $notifiable is AnonymousNotifiable &&
                                $channel === 'database'
                            )
                        )
                            await $this->sendToNotifiable(
                                $notifiable,
                                $notificationId,
                                clone $original,
                                $channel,
                            );
                    }
                },
            );
        }
    }

    // Get the notifiable's preferred locale for the notification.
    protected function preferredLocale(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): ?string {
        return $notification->locale ??
            $this->locale ??
            (
                $notifiable
                    is \Illuminate\Contracts\Translation\HasLocalePreference
                    ? $notifiable->preferredLocale()
                    : null
            );
    }

    // Send the given notification to the given notifiable via a channel.
    protected async function sendToNotifiable(
        NotifiableEntity $notifiable,
        string $id,
        Notification $notification,
        string $channel,
    ): Awaitable<void> {
        if ($notification->id is null || $notification->id === '')
            $notification->id = $id;
        if (
            !await $this->shouldSendNotification(
                $notifiable,
                $notification,
                $channel,
            )
        ) {
            await $this->events->dispatch(
                new NotificationSkipped($notifiable, $notification, $channel),
            );
            return;
        }
        $this->failedEventWasDispatched = false;
        try {
            $response = await $this->manager
                ->driver($channel)
                ->send($notifiable, $notification);
        } catch (\Throwable $exception) {
            /* HAKANA_IGNORE[RedundantTruthinessCheck] A NotificationFailed listener sets the flag during send(). */
            if (!$this->failedEventWasDispatched)
                await $this->events->dispatch(new NotificationFailed(
                    $notifiable,
                    $notification,
                    $channel,
                    dict['exception' => $exception],
                ));
            $this->failedEventWasDispatched = false;
            throw $exception;
        }
        $notification->afterSending($notifiable, $channel, $response);
        await $this->events->dispatch(
            new NotificationSent(
                $notifiable,
                $notification,
                $channel,
                $response,
            ),
        );
    }

    // Determines if the notification can be sent.
    protected async function shouldSendNotification(
        NotifiableEntity $notifiable,
        Notification $notification,
        string $channel,
    ): Awaitable<bool> {
        if (!$notification->shouldSend($notifiable, $channel)) return false;
        return await $this->events->until(
            new NotificationSending($notifiable, $notification, $channel),
        ) !==
            false;
    }

    // Queue the given notification instances.
    protected async function queueNotification(
        Notifiables $notifiables,
        Notification $notification,
        ?\Hacklar\Transaction $transaction,
    ): Awaitable<void> {
        $bus = $this->bus;
        if ($bus is null)
            throw new \InvalidArgumentException(
                'A queue dispatcher is required to queue notifications.',
            );
        $original = clone $notification;
        $commands = vec[];
        foreach ($this->formatNotifiables($notifiables) as $notifiable) {
            $notificationId = \Illuminate\Support\Str::uuid();
            foreach ($original->via($notifiable) as $channel) {
                $notification = clone $original;
                if ($notification->id is null || $notification->id === '')
                    $notification->id = $notificationId;
                if ($this->locale is nonnull)
                    $notification->locale = $this->locale;
                $connection = $notification->viaConnections()[$channel] ??
                    $notification->connection;
                $queue = $notification->viaQueues()[$channel] ??
                    $notification->queue;
                $delay = $notification->withDelay($notifiable, $channel) ??
                    $notification->delay;
                $job = (
                    new SendQueuedNotifications(
                        $notifiable,
                        $notification,
                        vec[$channel],
                    )
                )
                    ->onConnection($connection)
                    ->onQueue($queue)
                    ->delay($delay);
                $commands[] = $job->toQueuedCommand(
                    $this->manager->queuedNotifications(),
                );
            }
        }
        $dispatch = async () ==> {
            foreach ($commands as $command)
                await $bus->dispatch($command);
        };
        if ($transaction is nonnull) $transaction->afterCommit($dispatch);
        else await $dispatch();
    }

    // Format the notifiables into a list.
    protected function formatNotifiables(
        Notifiables $notifiables,
    ): vec<NotifiableEntity> {
        return $notifiables is vec<_> ? $notifiables : vec[$notifiables];
    }

    // Set the locale to be used when sending notifications.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function locale(?string $locale): this {
        $this->locale = $locale;
        return $this;
    }
}
