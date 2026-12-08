namespace Illuminate\Mail;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Contracts\Mail\Factory as MailFactory;

/**
 * Laravel's queued mailable job. Laravel serializes the mailable object
 * into the job; Hack cannot rebuild an object from its class name, so the
 * job carries the prepared mailable (Mailable::prepareForQueue()) and the
 * worker sends a Mailable with the same content (Mailable::fromQueue()).
 * The payload is encrypted and authenticated with the application key
 * (Hacklar\QueuedDelivery), as every queued mail is, so shouldBeEncrypted
 * is always true. The queue attributes are read from the mailable's class
 * when the job is made, as Laravel does; the worker runs the registered
 * mail.send handler, so tries, timeout and backoff are the handler's
 * registered options rather than these properties. Message groups,
 * deduplication and middleware are not ported.
 */
final class SendQueuedMailable
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Queue\InteractsWithQueue;
    use \Illuminate\Queue\Attributes\ReadsQueueAttributes;

    // The job name; it addresses queued mail already in the queue store.
    const string JOB = 'mail.send';

    // The number of times the job may be attempted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public ?int $tries = null;

    // The number of seconds the job can run before timing out.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public ?int $timeout = null;

    // The maximum number of unhandled exceptions to allow before failing.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public ?int $maxExceptions = null;

    // Indicates if the job should be encrypted: queued mail always is.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $shouldBeEncrypted = true;

    // Indicates if the job should be deleted when models are missing.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $deleteWhenMissingModels = false;

    // Indicates if the job should be marked as failed on timeout.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $failOnTimeout = false;

    // Indicates if worker crashes should count towards the maximum exceptions.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $countCrashesAsExceptions = false;

    /**
     * Create a new job instance. The mailable's connection and queue
     * properties win over its Connection and Queue attributes, as a Hack
     * mailable always declares the properties.
     */
    public function __construct(public Mailable $mailable) {
        $class = \HH\classname_to_class(\get_class($mailable));
        $this->afterCommit = $mailable
            is \Illuminate\Contracts\Queue\ShouldQueueAfterCommit
            ? true
            : null;
        $this->connection = $mailable->connection ??
            static::getAttributeValue(
                $class,
                \Illuminate\Queue\Attributes\Connection::class,
            )?->connection;
        $this->maxExceptions = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\MaxExceptions::class,
        )?->maxExceptions;
        $this->queue = $mailable->queue ??
            static::getAttributeValue(
                $class,
                \Illuminate\Queue\Attributes\Queue::class,
            )?->queue;
        $this->delay = $mailable->delay;
        $this->timeout = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\Timeout::class,
        )?->timeout;
        $this->tries = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\Tries::class,
        )?->tries;
        $this->deleteWhenMissingModels = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\DeleteWhenMissingModels::class,
        ) is nonnull;
        $this->failOnTimeout = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\FailOnTimeout::class,
        ) is nonnull;
        $this->countCrashesAsExceptions = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\CountCrashesAsExceptions::class,
        ) is nonnull;
    }

    /**
     * Handle the queued job: send the mailable through its mailer. Laravel
     * calls the mailable's send(); sendNow() reaches the same send for a
     * real mailer, and lets a mail fake record the mailable.
     */
    public async function handle(MailFactory $factory): Awaitable<void> {
        await $factory->mailer($this->mailable->mailer)
            ->sendNow($this->mailable);
    }

    // Get the number of seconds before a released mailable will be
    // available: the mailable class's Backoff attribute.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function backoff(): ?vec<int> {
        return static::getAttributeValue(
            \HH\classname_to_class(\get_class($this->mailable)),
            \Illuminate\Queue\Attributes\Backoff::class,
        )?->backoff;
    }

    // Determine the time at which the job should timeout: now plus the
    // mailable class's RetryFor attribute, as a timestamp.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function retryUntil(): ?int {
        $retryFor = static::getAttributeValue(
            \HH\classname_to_class(\get_class($this->mailable)),
            \Illuminate\Queue\Attributes\RetryFor::class,
        )?->retryFor;
        return $retryFor is null ? null : $this->currentTime() + $retryFor;
    }

    /**
     * Call the failed method on the mailable instance. Laravel calls the
     * mailable's failed() when it declares one; the worker rebuilds a
     * plain Mailable from the payload, so there is no mailable failure
     * hook to call and this does nothing.
     */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function failed(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ \Throwable $e): void {}

    // Get the display name for the queued job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function displayName(): string {
        return \get_class($this->mailable);
    }

    // Prepare the instance for cloning.
    public function __clone(): void {
        $this->mailable = clone $this->mailable;
    }

    // Hack-only: the bus command that pushes this job.
    public async function toQueuedCommand(): Awaitable<\Hacklar\QueuedCommand> {
        $entry = shape(
            'name' => self::JOB,
            'payload' => await $this->payload(),
        );
        $delay = $this->delay;
        if ($delay is nonnull && $delay > 0) $entry['delay'] = $delay;
        return $this->withJobOptions(
            new \Hacklar\QueuedCommand($entry, $this->connection, $this->queue),
        );
    }

    /**
     * Hack-only: stage the job in the caller's transaction, so it is
     * queued only if the transaction commits, and is available at $at
     * (default: now plus the delay).
     */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Part of the enqueue API. */
    public async function enqueue(
        \Hacklar\JobQueue $jobs,
        \Hacklar\Executor $transaction,
        ?int $at = null,
    ): Awaitable<string> {
        return await $jobs->enqueue(
            $transaction,
            self::JOB,
            await $this->payload(),
            $at ?? \time() + ($this->delay ?? 0),
        );
    }

    private async function payload(): Awaitable<string> {
        $prepared = await $this->mailable->prepareForQueue();
        $json = \json_encode($prepared);
        invariant($json is string, 'Cannot encode queued mail');
        return self::delivery(null)->seal($json);
    }

    /**
     * Hack-only: register the job's handler on a queue. The mail factory is
     * resolved when a job runs; the encrypter defaults to the container's,
     * or the configured application key.
     */
    public static function register(
        \Hacklar\JobQueue $jobs,
        (function(): MailFactory) $mailers,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Part of the enqueue API. */
        ?(function(): \Illuminate\Encryption\Encrypter) $encryption = null,
    ): void {
        $delivery = self::delivery($encryption);
        $jobs->register(self::JOB, async $payload ==> {
            $opened = $delivery->open($payload);
            if ($opened['legacy'])
                throw new \Illuminate\Queue\InvalidPayloadException(
                    'Unencrypted queued mail',
                );
            try {
                $job = self::fromPayload($opened['payload']);
            } catch (\Throwable $_) {
                throw new \Illuminate\Queue\InvalidPayloadException(
                    'Invalid queued mail',
                );
            }
            await $job->handle($mailers());
        });
    }

    // Hack-only: the job a queued payload describes.
    public static function fromPayload(string $payload): SendQueuedMailable {
        $queued = self::fields(
            \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS),
        );
        return new SendQueuedMailable(Mailable::fromQueue(shape(
            'class' => ($queued['class'] ?? null) as string,
            'mailer' => ($queued['mailer'] ?? null) as ?string,
            'locale' => ($queued['locale'] ?? null) as ?string,
            'from' => self::recipients(($queued['from'] ?? null)),
            'to' => self::recipients(($queued['to'] ?? null)),
            'cc' => self::recipients(($queued['cc'] ?? null)),
            'bcc' => self::recipients(($queued['bcc'] ?? null)),
            'replyTo' => self::recipients(($queued['replyTo'] ?? null)),
            'subject' => ($queued['subject'] ?? null) as string,
            'html' => ($queued['html'] ?? null) as ?string,
            'text' => ($queued['text'] ?? null) as ?string,
            'attachments' => Vec\map(
                self::items(($queued['attachments'] ?? null)),
                $item ==> {
                    $item = self::fields($item);
                    return shape(
                        'file' => ($item['file'] ?? null) as string,
                        'options' => self::options(($item['options'] ?? null)),
                    );
                },
            ),
            'rawAttachments' => Vec\map(
                self::items(($queued['rawAttachments'] ?? null)),
                $item ==> {
                    $item = self::fields($item);
                    return shape(
                        'data' => ($item['data'] ?? null) as string,
                        'name' => ($item['name'] ?? null) as string,
                        'options' => self::options(($item['options'] ?? null)),
                    );
                },
            ),
            'diskAttachments' => Vec\map(
                self::items(($queued['diskAttachments'] ?? null)),
                $item ==> {
                    $item = self::fields($item);
                    return shape(
                        'disk' => ($item['disk'] ?? null) as ?string,
                        'path' => ($item['path'] ?? null) as string,
                        'name' => ($item['name'] ?? null) as string,
                        'options' => self::options(($item['options'] ?? null)),
                    );
                },
            ),
            'tags' => Vec\map(
                self::items(($queued['tags'] ?? null)),
                $tag ==> $tag as string,
            ),
            'metadata' => Dict\map(
                self::fields(($queued['metadata'] ?? null)),
                $value ==> $value as arraykey,
            ),
            'headers' => Vec\map(
                self::items(($queued['headers'] ?? null)),
                $header ==> {
                    $header = self::items($header);
                    return tuple(
                        ($header[0] ?? null) as string,
                        ($header[1] ?? null) as string,
                    );
                },
            ),
            'priority' => ($queued['priority'] ?? null) as ?int,
            'parts' => Vec\map(
                self::items(($queued['parts'] ?? null)),
                $item ==> {
                    $item = self::fields($item);
                    return shape(
                        'data' => ($item['data'] ?? null) as string,
                        'name' => ($item['name'] ?? null) as ?string,
                        'type' => ($item['type'] ?? null) as string,
                        'inline' => ($item['inline'] ?? null) as bool,
                        'cid' => ($item['cid'] ?? null) as ?string,
                    );
                },
            ),
        )));
    }

    // The decoded payload is checked field by field: `as` cannot check
    // a shape holding vecs and dicts.
    private static function fields(mixed $value): dict<string, mixed> {
        // An empty object may arrive as [].
        if ($value is vec<_> && C\is_empty($value)) return dict[];
        if (!($value is dict<_, _>))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued mail',
            );
        $fields = dict[];
        foreach ($value as $key => $field)
            $fields[(string)$key] = $field;
        return $fields;
    }

    private static function items(mixed $value): vec<mixed> {
        if (!($value is vec<_>))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued mail',
            );
        return $value;
    }

    private static function recipients(mixed $value): vec<MailableRecipient> {
        return Vec\map(
            self::items($value),
            $item ==> {
                $item = self::fields($item);
                return shape(
                    'name' => ($item['name'] ?? null) as ?string,
                    'address' => ($item['address'] ?? null) as string,
                );
            },
        );
    }

    private static function options(mixed $value): AttachmentOptions {
        $options = shape();
        foreach (self::fields($value) as $key => $option) {
            if ($key === 'as') $options['as'] = $option as ?string;
            else if ($key === 'mime') $options['mime'] = $option as ?string;
        }
        return $options;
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
