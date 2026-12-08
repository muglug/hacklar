namespace HackCompat\Notifications;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Notifications\{AnonymousNotifiable, Notification};

// A notification or notifiable in a queued job: its class and encoded data.
type QueuedNotificationValue = shape('class' => string, 'data' => mixed);

/**
 * The typed registry queued notifications are rebuilt from. Laravel
 * serializes the notification and its notifiables into the job (and
 * re-fetches models by key); Hack cannot rebuild an object from its class
 * name, so each queued notification class, and each notifiable class other
 * than AnonymousNotifiable, registers an encoder to JSON-encodable data
 * and a decoder back. Register the same codecs on the producer and the
 * worker (the ChannelManager's queuedNotifications()).
 */
final class QueuedNotifications {
    private dict<string, (function(Notification): mixed)>
        $notificationEncoders = dict[];
    private dict<string, (function(mixed): Notification)>
        $notificationDecoders = dict[];
    private dict<string, (function(NotifiableEntity): mixed)>
        $notifiableEncoders = dict[];
    private dict<string, (function(mixed): Awaitable<NotifiableEntity>)>
        $notifiableDecoders = dict[];

    // Register how a notification class is queued.
    public function notification<<<__Enforceable>> reify T as Notification>(
        (function(T): mixed) $encode,
        (function(mixed): T) $decode,
    ): this {
        $class = \HH\ReifiedGenerics\get_classname<T>();
        $this->notificationEncoders[$class] = $n ==> $encode($n as T);
        $this->notificationDecoders[$class] = $decode;
        return $this;
    }

    // Register how a notifiable class is queued; decoding may load it.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function notifiable<<<__Enforceable>> reify T as NotifiableEntity>(
        (function(T): mixed) $encode,
        (function(mixed): Awaitable<T>) $decode,
    ): this {
        $class = \HH\ReifiedGenerics\get_classname<T>();
        $this->notifiableEncoders[$class] = $n ==> $encode($n as T);
        $this->notifiableDecoders[$class] = async $data ==>
            await $decode($data);
        return $this;
    }

    public function encodeNotification(
        Notification $notification,
    ): QueuedNotificationValue {
        $class = \get_class($notification);
        $encode = $this->notificationEncoders[$class] ?? null;
        if ($encode is null)
            throw new \LogicException(
                'Register queued notification ['.$class.'] before queueing it.',
            );
        return shape('class' => $class, 'data' => $encode($notification));
    }

    public function decodeNotification(
        QueuedNotificationValue $value,
    ): Notification {
        $decode = $this->notificationDecoders[$value['class']] ?? null;
        if ($decode is null)
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Unregistered queued notification ['.$value['class'].']',
            );
        return $decode($value['data']);
    }

    public function encodeNotifiable(
        NotifiableEntity $notifiable,
    ): QueuedNotificationValue {
        $class = \get_class($notifiable);
        if ($notifiable is AnonymousNotifiable)
            return shape('class' => $class, 'data' => $notifiable->routes);
        $encode = $this->notifiableEncoders[$class] ?? null;
        if ($encode is null)
            throw new \LogicException(
                'Register queued notifiable ['.
                $class.
                '] before queueing to it.',
            );
        return shape('class' => $class, 'data' => $encode($notifiable));
    }

    public async function decodeNotifiable(
        QueuedNotificationValue $value,
    ): Awaitable<NotifiableEntity> {
        if ($value['class'] === nameof AnonymousNotifiable) {
            $notifiable = new AnonymousNotifiable();
            $routes = $value['data'];
            if ($routes is dict<_, _>)
                $notifiable->routes =
                    Dict\map_keys($routes, $channel ==> (string)$channel);
            return $notifiable;
        }
        $decode = $this->notifiableDecoders[$value['class']] ?? null;
        if ($decode is null)
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Unregistered queued notifiable ['.$value['class'].']',
            );
        return await $decode($value['data']);
    }

    // Whether the notification class is registered.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasNotification(string $class): bool {
        return C\contains_key($this->notificationDecoders, $class);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Inspection API. */
    public function notificationClasses(): vec<string> {
        return Vec\keys($this->notificationDecoders);
    }
}
