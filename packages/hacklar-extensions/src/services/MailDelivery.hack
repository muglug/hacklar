namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str, Vec};
type StoredMailAttachment = shape(
    'key' => string,
    ?'disk' => string,
    ?'name' => string,
    ?'type' => string,
    ?'cid' => string,
);

final class MailDelivery {
    const string JOB = 'mail.send';
    const int MAX_ATTACHMENT_BYTES = 25 * 1024 * 1024;
    private \Hacklar\QueuedDelivery $queued;

    public function __construct(
        private (function(): \Hacklar\Mailer) $mailer,
        private (function(): \Illuminate\Filesystem\FilesystemManager) $storage,
        ?(function(): \Illuminate\Encryption\Encrypter) $queueEncryption = null,
    ) {
        $this->queued =
            new \Hacklar\QueuedDelivery(self::JOB, $queueEncryption);
    }

    public function register(\Hacklar\JobQueue $jobs): void {
        $jobs->register(self::JOB, async $payload ==> {
            $opened = $this->queued->open($payload);
            try {
                list($message, $stored) = self::decode($opened['payload']);
            } catch (\Throwable $_) {
                throw new \Hacklar\InvalidJobPayload('Invalid queued mail');
            }
            await $this->send($message, $stored);
        });
    }

    public async function enqueue(
        \Hacklar\JobQueue $jobs,
        \Hacklar\Executor $tx,
        \Hacklar\MailMessage $message,
        int $at,
        vec<\Hacklar\StoredMailAttachment> $stored = vec[],
    ): Awaitable<string> {
        \Hacklar\MessageMailer::validateMetadata($message);
        self::available($message);
        foreach ($stored as $attachment)
            self::name($attachment);
        $inline = $message['attachments'] ?? null;
        if ($inline is nonnull)
            $message['attachments'] = Vec\map($inline, $file ==> {
                $file['bytes'] = \base64_encode($file['bytes']);
                return $file;
            });
        $payload =
            \json_encode(shape('message' => $message, 'stored' => $stored));
        invariant($payload is string, 'Cannot encode queued mail');
        return await $jobs->enqueue(
            $tx,
            self::JOB,
            $this->queued->seal($payload),
            $at,
        );
    }

    public async function send(
        \Hacklar\MailMessage $message,
        vec<\Hacklar\StoredMailAttachment> $stored = vec[],
    ): Awaitable<void> {
        \Hacklar\MessageMailer::validateMetadata($message);
        $remaining = self::available($message);
        if (!C\is_empty($stored)) {
            $storage = ($this->storage)();
            $attachments = $message['attachments'] ?? vec[];
            foreach ($stored as $reference) {
                $file = await self::readAttachment(
                    $storage,
                    $reference,
                    $remaining,
                );
                $remaining -= Str\length($file['bytes']);
                $attachments[] = $file;
            }
            $message['attachments'] = $attachments;
        }
        await ($this->mailer)()->deliver($message);
    }

    private static function available(\Hacklar\MailMessage $message): int {
        $remaining = self::MAX_ATTACHMENT_BYTES;
        foreach ($message['attachments'] ?? vec[] as $file) {
            $remaining -= Str\length($file['bytes']);
            invariant($remaining >= 0, 'Mail attachments exceed 25 MiB');
        }
        return $remaining;
    }

    private static function name(
        \Hacklar\StoredMailAttachment $reference,
    ): string {
        invariant(
            \Illuminate\Filesystem\LocalFilesystemAdapter::validKey(
                $reference['key'],
            ),
            'Invalid attachment key',
        );
        $name =
            $reference['name'] ?? C\lastx(Str\split($reference['key'], '/'));
        invariant(
            $name !== '' && !Regex\matches($name, re'#[/\\\\\x00-\x1f\x7f]#'),
            'Invalid attachment name',
        );
        return $name;
    }

    private static async function readAttachment(
        \Illuminate\Filesystem\FilesystemManager $storage,
        \Hacklar\StoredMailAttachment $reference,
        int $remaining,
    ): Awaitable<\Hacklar\MailAttachment> {
        $name = self::name($reference);
        $disk = $storage->get($reference['disk'] ?? null);
        $key = $reference['key'];
        $metadata = await $disk->stat($key);
        invariant(
            $metadata is nonnull,
            'Mail attachment was not found on storage',
        );
        invariant(
            $metadata['size'] <= $remaining,
            'Mail attachments exceed 25 MiB',
        );
        $type = $reference['type'] ??
            Str\trim(Str\split($metadata['type'], ';', 2)[0]);
        if ($type === '') $type = 'application/octet-stream';
        invariant(
            Regex\matches($type, re'#^[A-Za-z0-9_.+-]+/[A-Za-z0-9_.+-]+$#D'),
            'Invalid attachment content type',
        );
        $source = await $disk->readStream($key);
        invariant(
            $source is nonnull,
            'Mail attachment was not found on storage',
        );
        try {
            // The file can change after stat(), so enforce the budget on the stream.
            $bytes = await $source->readAllAsync($remaining + 1);
            invariant(
                Str\length($bytes) <= $remaining,
                'Mail attachments exceed 25 MiB',
            );
        } finally {
            $source->close();
        }
        $file = shape('name' => $name, 'bytes' => $bytes, 'type' => $type);
        $cid = $reference['cid'] ?? null;
        if ($cid is nonnull) {
            invariant(
                Regex\matches($cid, re'/^[A-Za-z0-9_.@+-]+$/D'),
                'Invalid attachment content ID',
            );
            $file['cid'] = $cid;
        }
        return $file;
    }

    private static function decode(
        string $payload,
    ): (\Hacklar\MailMessage, vec<\Hacklar\StoredMailAttachment>) {
        $parsed = self::decodeObject($payload);
        $raw = ($parsed['message'] ?? null) as dict<_, _>;
        $message = shape(
            'to' => self::strings($raw['to'] ?? null),
            'subject' => ($raw['subject'] ?? null) as string,
            'text' => ($raw['text'] ?? null) as string,
        );
        if (isset($raw['from'])) $message['from'] = $raw['from'] as string;
        if (isset($raw['html'])) $message['html'] = $raw['html'] as string;
        if (isset($raw['cc'])) $message['cc'] = self::strings($raw['cc']);
        if (isset($raw['bcc'])) $message['bcc'] = self::strings($raw['bcc']);
        if (isset($raw['reply_to']))
            $message['reply_to'] = self::strings($raw['reply_to']);
        if (isset($raw['headers']))
            $message['headers'] =
                self::values($raw['headers'], $value ==> $value as string);
        if (isset($raw['tags']))
            $message['tags'] =
                self::values($raw['tags'], $value ==> $value as string);
        if (isset($raw['resend_template'])) {
            $template = $raw['resend_template'] as dict<_, _>;
            $details = shape('id' => ($template['id'] ?? null) as string);
            if (isset($template['variables']))
                $details['variables'] =
                    self::values($template['variables'], self::templateValue<>);
            $message['resend_template'] = $details;
        }
        if (isset($raw['attachments']))
            $message['attachments'] = Vec\map(
                $raw['attachments'] as vec<_>,
                self::decodeAttachment<>,
            );
        $stored = Vec\map(
            ($parsed['stored'] ?? null) as vec<_>,
            $file ==> $file as \Hacklar\StoredMailAttachment,
        );
        return tuple($message, $stored);
    }

    private static function decodeObject(
        string $payload,
    ): dict<arraykey, mixed> {
        return \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }

    private static function strings(mixed $items): vec<string> {
        return Vec\map($items as vec<_>, $item ==> $item as string);
    }

    private static function templateValue(
        mixed $value,
    ): \Hacklar\ResendTemplateValue {
        invariant(
            $value is string || $value is int || $value is float,
            'Invalid queued Resend template variable',
        );
        return $value;
    }

    private static function values<T>(
        mixed $items,
        (function(mixed): T) $parse,
    ): dict<string, T> {
        $values = dict[];
        $entries = $items as dict<_, _>;
        foreach ($entries as $key => $value)
            $values[$key as string] = $parse($value);
        return $values;
    }

    private static function decodeAttachment(
        mixed $item,
    ): \Hacklar\MailAttachment {
        $file = $item as \Hacklar\MailAttachment;
        $bytes = \base64_decode($file['bytes'], true);
        invariant($bytes is string, 'Invalid queued attachment bytes');
        $file['bytes'] = $bytes;
        return $file;
    }
}
