namespace Illuminate\Notifications;

use namespace HH\Lib\Vec;
use type HackCompat\Notifications\{
    NotifiableEntity,
    QueuedNotificationValue,
    QueuedNotifications,
};
use type Illuminate\Contracts\Notifications\Notifiables;

/**
 * Laravel's queued notification job. Laravel serializes the notification
 * and notifiables (re-fetching models by key); Hack cannot rebuild an
 * object from its class name, so the job carries each one's class and the
 * data its registered codec produced (HackCompat\Notifications\
 * QueuedNotifications), and the worker decodes them before sending. The
 * payload is always encrypted and authenticated with the application key
 * (Hacklar\QueuedDelivery), as Laravel's ShouldBeEncrypted does. The
 * notification's tries, timeout, backoff and retry attributes, failed()
 * and middleware are not ported.
 */
final class SendQueuedNotifications
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    use \Illuminate\Bus\Queueable;

    // The job name; it addresses queued notifications already in the queue store.
    const string JOB = 'notification.send';

    // The notifiable entities that should receive the notification.
    public vec<NotifiableEntity> $notifiables;

    // Indicates if the job should be encrypted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $shouldBeEncrypted = true;

    // Indicates if the job should be deleted when models are missing.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $deleteWhenMissingModels = false;

    // Create a new job instance.
    public function __construct(
        Notifiables $notifiables,
        public Notification $notification,
        public ?vec<string> $channels = null,
    ) {
        $this->notifiables =
            $notifiables is vec<_> ? $notifiables : vec[$notifiables];
        if (
            $notification
                is \Illuminate\Contracts\Events\ShouldDispatchAfterCommit
        )
            $this->afterCommit = true;
        else $this->afterCommit = $notification->afterCommit;
    }

    // Send the notifications.
    public async function handle(ChannelManager $manager): Awaitable<void> {
        await $manager->sendNow(
            $this->notifiables,
            $this->notification,
            $this->channels,
        );
    }

    // Get the display name for the queued job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function displayName(): string {
        return \get_class($this->notification);
    }

    // Hack-only: the bus command that pushes this job.
    public function toQueuedCommand(
        QueuedNotifications $registry,
    ): \Hacklar\QueuedCommand {
        $entry = shape(
            'name' => self::JOB,
            'payload' => $this->payload($registry),
        );
        $delay = $this->delay;
        if ($delay is nonnull && $delay > 0) $entry['delay'] = $delay;
        return
            new \Hacklar\QueuedCommand($entry, $this->connection, $this->queue);
    }

    /**
     * Hack-only: stage the job in the caller's transaction, so it is
     * queued only if the transaction commits, and is available at $at
     * (default: now plus the delay).
     */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function enqueue(
        \Hacklar\JobQueue $jobs,
        \Hacklar\Executor $transaction,
        QueuedNotifications $registry,
        ?int $at = null,
    ): Awaitable<string> {
        return await $jobs->enqueue(
            $transaction,
            self::JOB,
            $this->payload($registry),
            $at ?? \time() + ($this->delay ?? 0),
        );
    }

    private function payload(QueuedNotifications $registry): string {
        $notification = $this->notification;
        $json = \Hacklar\QueuedCommand::encodeJson(dict[
            'notification' => $registry->encodeNotification($notification),
            'id' => $notification->id,
            'locale' => $notification->locale,
            'notifiables' => Vec\map(
                $this->notifiables,
                $notifiable ==> $registry->encodeNotifiable($notifiable),
            ),
            'channels' => $this->channels,
        ]);
        return self::delivery(null)->seal($json);
    }

    /**
     * Hack-only: register the job's handler on a queue. The channel manager
     * is resolved when a job runs; the encrypter defaults to the
     * container's, or the configured application key.
     */
    public static function register(
        \Hacklar\JobQueue $jobs,
        (function(): ChannelManager) $manager,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(): \Illuminate\Encryption\Encrypter) $encryption = null,
    ): void {
        $delivery = self::delivery($encryption);
        $jobs->register(self::JOB, async $payload ==> {
            $opened = $delivery->open($payload);
            if ($opened['legacy'])
                throw new \Illuminate\Queue\InvalidPayloadException(
                    'Unencrypted queued notification',
                );
            $channels = $manager();
            $job = await self::fromPayload(
                $opened['payload'],
                $channels->queuedNotifications(),
            );
            await $job->handle($channels);
        });
    }

    // Hack-only: the job a queued payload describes.
    public static async function fromPayload(
        string $payload,
        QueuedNotifications $registry,
    ): Awaitable<SendQueuedNotifications> {
        try {
            $fields = \Hacklar\QueuedCommand::stringKeyed(
                \Hacklar\QueuedCommand::decodeJson($payload),
            );
            $notification = $registry->decodeNotification(
                self::value($fields['notification'] ?? null),
            );
            $notification->id = ($fields['id'] ?? null) as ?string;
            $notification->locale = ($fields['locale'] ?? null) as ?string;
            $notifiables = vec[];
            $encoded = ($fields['notifiables'] ?? null) as vec<_>;
            foreach ($encoded as $value)
                $notifiables[] =
                    await $registry->decodeNotifiable(self::value($value));
            $channels = $fields['channels'] ?? null;
            return new SendQueuedNotifications(
                $notifiables,
                $notification,
                $channels is null
                    ? null
                    : Vec\map($channels as vec<_>, $c ==> $c as string),
            );
        } catch (\Illuminate\Queue\InvalidPayloadException $error) {
            throw $error;
        } catch (\Throwable $_) {
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Invalid queued notification',
            );
        }
    }

    private static function value(mixed $value): QueuedNotificationValue {
        $fields = \Hacklar\QueuedCommand::stringKeyed($value);
        return shape(
            'class' => ($fields['class'] ?? null) as string,
            'data' => $fields['data'] ?? null,
        );
    }

    private static function delivery(
        ?(function(): \Illuminate\Encryption\Encrypter) $encryption,
    ): \Hacklar\QueuedDelivery {
        return new \Hacklar\QueuedDelivery(
            self::JOB,
            $encryption ??
                () ==> {
                    $container = \Illuminate\Container\Container::getInstance();
                    return $container->bound<\Illuminate\Encryption\Encrypter>()
                        ? $container->get<\Illuminate\Encryption\Encrypter>()
                        : \Hacklar\EncryptionConfig::configured();
                },
        );
    }
}
