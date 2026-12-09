namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Notifications\{NotifiableEntity, NotificationChannel};
use type Illuminate\Contracts\Notifications\{Dispatcher, Factory, Notifiables};
use type Illuminate\Contracts\Translation\HasLocalePreference;
use type Illuminate\Notifications\{AnonymousNotifiable, Notification};

// A notification the fake recorded.
type SentNotification = shape(
    'notification' => Notification,
    'channels' => vec<string>,
    'notifiable' => NotifiableEntity,
    'locale' => ?string,
);

// Filters recorded notifications by the notification and its channels.
type NotificationFilter = (function(Notification, vec<string>): bool);

// What assertSentTo() takes after the notification class: a filter or a
// number of times.
case type NotificationFakeCallback = NotificationFilter | int;

/**
 * Laravel's notification fake. Notifications are named by class
 * (classname<Notification>); Laravel's form taking only a closure typed by
 * its first parameter needs reflection and is not ported, and filters take
 * the notification and its channels (Laravel spreads the notifiable and
 * locale too). Laravel files notifications under the notifiable's class and
 * key; here a notifiable matches itself, a model with the same class and
 * key, or, for on-demand assertions, any AnonymousNotifiable.
 * serializeAndRestore() round-trips each notification through the typed
 * HackCompat\Notifications\QueuedNotifications registry given to it, as
 * Hack cannot serialize and rebuild an arbitrary object.
 * Failed assertions throw invariant violations.
 */
final class NotificationFake implements Dispatcher, Factory, Fake {
    use \Illuminate\Support\Traits\Conditionable;

    protected vec<SentNotification> $notifications = vec[];

    // Locale used when sending notifications.
    public ?string $locale = null;

    // The registry notifications are round-tripped through before they
    // are recorded, when serializeAndRestore() is on.
    protected ?\HackCompat\Notifications\QueuedNotifications
        $serializeAndRestore = null;

    /**
     * Specify that notifications should be serialized and restored when
     * being "sent". Laravel takes a boolean and uses PHP serialization;
     * here the registry the notification classes are queued through is
     * given, and null turns it off.
     */
    public function serializeAndRestore(
        ?\HackCompat\Notifications\QueuedNotifications $registry,
    ): this {
        $this->serializeAndRestore = $registry;
        return $this;
    }

    // Serialize and then unserialize the notification to simulate the
    // queueing process.
    protected function serializeAndRestoreNotification(
        Notification $notification,
    ): Notification {
        $registry = $this->serializeAndRestore;
        if ($registry is null) return $notification;
        $value = $registry->encodeNotification($notification);
        $value['data'] = \Hacklar\QueuedCommand::decodeJson(
            \Hacklar\QueuedCommand::encodeJson($value['data']),
        );
        $restored = $registry->decodeNotification($value);
        $restored->id = $notification->id;
        $restored->locale = $notification->locale;
        return $restored;
    }

    public function assertSentOnDemand(
        classname<Notification> $notification,
        ?NotificationFakeCallback $callback = null,
    ): void {
        $this->assertSentTo(
            new AnonymousNotifiable(),
            $notification,
            $callback,
        );
    }

    public function assertSentTo(
        Notifiables $notifiable,
        classname<Notification> $notification,
        ?NotificationFakeCallback $callback = null,
    ): void {
        if ($notifiable is vec<_>) {
            if (C\is_empty($notifiable))
                throw new \Exception('No notifiable given.');
            foreach ($notifiable as $single)
                $this->assertSentTo($single, $notification, $callback);
            return;
        }
        if ($callback is int) {
            $this->assertSentToTimes($notifiable, $notification, $callback);
            return;
        }
        invariant(
            !C\is_empty($this->sent($notifiable, $notification, $callback)),
            '%s',
            'The expected ['.$notification.'] notification was not sent.',
        );
    }

    public function assertSentOnDemandTimes(
        classname<Notification> $notification,
        int $times = 1,
    ): void {
        $this->assertSentToTimes(
            new AnonymousNotifiable(),
            $notification,
            $times,
        );
    }

    public function assertSentOnDemandOnce(
        classname<Notification> $notification,
    ): void {
        $this->assertSentOnDemandTimes($notification, 1);
    }

    public function assertSentToTimes(
        NotifiableEntity $notifiable,
        classname<Notification> $notification,
        int $times = 1,
    ): void {
        $count = C\count($this->sent($notifiable, $notification));
        invariant(
            $times === $count,
            '%s',
            'Expected ['.
            $notification.
            '] to be sent '.
            $times.
            ' times, but was sent '.
            $count.
            ' times.',
        );
    }

    public function assertSentToOnce(
        NotifiableEntity $notifiable,
        classname<Notification> $notification,
    ): void {
        $this->assertSentToTimes($notifiable, $notification, 1);
    }

    public function assertNotSentTo(
        Notifiables $notifiable,
        classname<Notification> $notification,
        ?NotificationFilter $callback = null,
    ): void {
        if ($notifiable is vec<_>) {
            if (C\is_empty($notifiable))
                throw new \Exception('No notifiable given.');
            foreach ($notifiable as $single)
                $this->assertNotSentTo($single, $notification, $callback);
            return;
        }
        invariant(
            C\is_empty($this->sent($notifiable, $notification, $callback)),
            '%s',
            'The unexpected ['.$notification.'] notification was sent.',
        );
    }

    public function assertNothingSent(): void {
        $names = Vec\unique(Vec\map(
            $this->notifications,
            $sent ==> \get_class($sent['notification']),
        ));
        invariant(
            C\is_empty($this->notifications),
            '%s',
            "The following notifications were sent unexpectedly:\n\n- ".
            Str\join($names, "\n- ").
            "\n",
        );
    }

    public function assertNothingSentTo(Notifiables $notifiable): void {
        if ($notifiable is vec<_>) {
            if (C\is_empty($notifiable))
                throw new \Exception('No notifiable given.');
            foreach ($notifiable as $single)
                $this->assertNothingSentTo($single);
            return;
        }
        invariant(
            !C\any(
                $this->notifications,
                $sent ==>
                    self::sameNotifiable($sent['notifiable'], $notifiable),
            ),
            '%s',
            'Notifications were sent unexpectedly.',
        );
    }

    public function assertSentTimes(
        classname<Notification> $notification,
        int $expectedCount,
    ): void {
        $actualCount = C\count(Vec\filter(
            $this->notifications,
            $sent ==> \get_class($sent['notification']) === $notification,
        ));
        invariant(
            $expectedCount === $actualCount,
            '%s',
            'Expected ['.
            $notification.
            '] to be sent '.
            self::times($expectedCount).
            ', but was sent '.
            self::times($actualCount).
            '.',
        );
    }

    public function assertCount(int $expectedCount): void {
        $actualCount = C\count($this->notifications);
        invariant(
            $expectedCount === $actualCount,
            '%s',
            'Expected '.
            $expectedCount.
            ' notifications to be sent, but '.
            $actualCount.
            ' were sent.',
        );
    }

    // The notifications of a class sent to a notifiable that pass the filter.
    public function sent(
        NotifiableEntity $notifiable,
        classname<Notification> $notification,
        ?NotificationFilter $callback = null,
    ): vec<Notification> {
        return Vec\map(
            Vec\filter(
                $this->notificationsFor($notifiable, $notification),
                $sent ==> $callback is null ||
                    $callback($sent['notification'], $sent['channels']),
            ),
            $sent ==> $sent['notification'],
        );
    }

    public function hasSent(
        NotifiableEntity $notifiable,
        classname<Notification> $notification,
    ): bool {
        return !C\is_empty($this->notificationsFor($notifiable, $notification));
    }

    protected function notificationsFor(
        NotifiableEntity $notifiable,
        classname<Notification> $notification,
    ): vec<SentNotification> {
        return Vec\filter(
            $this->notifications,
            $sent ==> \get_class($sent['notification']) === $notification &&
                self::sameNotifiable($sent['notifiable'], $notifiable),
        );
    }

    public async function send(
        Notifiables $notifiables,
        Notification $notification,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<void> {
        await $this->sendNow($notifiables, $notification);
    }

    public async function sendNow(
        Notifiables $notifiables,
        Notification $notification,
        ?vec<string> $channels = null,
    ): Awaitable<void> {
        $list = $notifiables is vec<_> ? $notifiables : vec[$notifiables];
        foreach ($list as $notifiable) {
            $notification->id ??= \Illuminate\Support\Str::uuid();
            $notifiableChannels = Vec\filter(
                $channels ?? $notification->via($notifiable),
                $channel ==> $notification->shouldSend($notifiable, $channel),
            );
            if (C\is_empty($notifiableChannels)) continue;
            $this->notifications[] = shape(
                'notification' =>
                    $this->serializeAndRestoreNotification($notification),
                'channels' => $notifiableChannels,
                'notifiable' => $notifiable,
                'locale' => $notification->locale ??
                    $this->locale ??
                    (
                        $notifiable is HasLocalePreference
                            ? $notifiable->preferredLocale()
                            : null
                    ),
            );
        }
    }

    // Laravel's fake has no channels; it returns null where Hack's
    // contract needs a channel, so this throws.
    public function channel(?string $name = null): NotificationChannel {
        throw new \LogicException(
            'The notification fake has no channel '.($name ?? 'default').'.',
        );
    }

    // Set the locale of notifications.
    public function locale(string $locale): this {
        $this->locale = $locale;
        return $this;
    }

    public function sentNotifications(): vec<SentNotification> {
        return $this->notifications;
    }

    private static function sameNotifiable(
        NotifiableEntity $sent,
        NotifiableEntity $expected,
    ): bool {
        /* HAKANA_IGNORE[StrictObjectEquality] The same notifiable object matches itself. */
        if ($sent === $expected) return true;
        if ($sent is AnonymousNotifiable && $expected is AnonymousNotifiable)
            return true;
        return $sent is \Illuminate\Database\Eloquent\Model<_, _, _, _, _> &&
            $expected is \Illuminate\Database\Eloquent\Model<_, _, _, _, _> &&
            \get_class($sent) === \get_class($expected) &&
            $sent->getKey() === $expected->getKey();
    }

    private static function times(int $count): string {
        return $count.' '.($count === 1 ? 'time' : 'times');
    }
}
