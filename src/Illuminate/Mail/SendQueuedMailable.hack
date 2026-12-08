namespace Illuminate\Mail;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Contracts\Mail\Factory as MailFactory;

/**
 * Laravel's queued mailable job. Laravel serializes the mailable object
 * into the job; Hack cannot rebuild an object from its class name, so the
 * job carries the prepared mailable (Mailable::prepareForQueue()) and the
 * worker sends a Mailable with the same content (Mailable::fromQueue()).
 * The payload is encrypted and authenticated with the application key
 * (Hacklar\QueuedDelivery), as every queued mail is. Laravel's retry and
 * timeout attributes, middleware, message groups and deduplication are not
 * ported.
 */
final class SendQueuedMailable {
    // The job name; it addresses queued mail already in the queue store.
    const string JOB = 'mail.send';

    // The name of the connection the job should be sent to.
    public ?string $connection = null;

    // The name of the queue the job should be sent to.
    public ?string $queue = null;

    // The number of seconds before the job should be made available.
    public ?int $delay = null;

    // Create a new job instance.
    public function __construct(public Mailable $mailable) {
        $this->connection = $mailable->connection;
        $this->queue = $mailable->queue;
        $this->delay = $mailable->delay;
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

    // Get the display name for the queued job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function displayName(): string {
        return \get_class($this->mailable);
    }

    // Hack-only: the bus command that pushes this job.
    public async function toQueuedCommand(): Awaitable<\Hacklar\QueuedCommand> {
        $entry = shape(
            'name' => self::JOB,
            'payload' => await $this->payload(),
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
