namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str};

abstract class MessageMailer implements \Hacklar\Mailer {
    public function send(
        string $recipient,
        string $subject,
        string $text,
    ): Awaitable<void> {
        return $this->deliver(
            shape(
                'to' => vec[$recipient],
                'subject' => $subject,
                'text' => $text,
            ),
        );
    }
    abstract public function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void>;

    public static function validateMetadata(
        \Hacklar\MailMessage $message,
    ): void {
        $from = $message['from'] ?? null;
        invariant(
            $from is null ||
                (
                    Str\trim($from) !== '' &&
                    !Regex\matches($from, re'/[\x00-\x1f\x7f]/')
                ),
            'Invalid mail sender',
        );
        $reserved = keyset[
            'bcc',
            'cc',
            'content-disposition',
            'content-transfer-encoding',
            'content-type',
            'date',
            'from',
            'message-id',
            'mime-version',
            'reply-to',
            'return-path',
            'sender',
            'subject',
            'to',
        ];
        $seen = keyset[];
        foreach ($message['headers'] ?? dict[] as $name => $value) {
            $key = Str\lowercase($name);
            invariant(
                Regex\matches($name, re'/^[!-9;-~]{1,126}$/D') &&
                    Regex\matches($value, re'/^[ -~]+$/D') &&
                    Str\length($name) + Str\length($value) <= 996,
                'Invalid mail header',
            );
            invariant(
                !C\contains($reserved, $key) && !C\contains($seen, $key),
                'Reserved or duplicate mail header',
            );
            $seen[] = $key;
        }
        foreach ($message['tags'] ?? dict[] as $name => $value)
            invariant(
                Regex\matches($name, re'/^[A-Za-z0-9_-]{1,256}$/D') &&
                    Regex\matches($value, re'/^[A-Za-z0-9_-]{1,256}$/D'),
                'Invalid mail tag',
            );
        $template = $message['resend_template'] ?? null;
        if ($template is nonnull) {
            invariant(
                $message['text'] === '' && ($message['html'] ?? '') === '',
                'Resend templates supply the mail body',
            );
            self::validateTemplate($template);
        }
    }

    private static function validateTemplate(
        \Hacklar\ResendTemplate $template,
    ): void {
        invariant(
            Str\trim($template['id']) !== '' &&
                !Regex\matches($template['id'], re'/[\x00-\x1f\x7f]/'),
            'Invalid Resend template ID',
        );
        foreach ($template['variables'] ?? dict[] as $name => $value) {
            invariant(
                Regex\matches($name, re'/^[A-Za-z0-9_]{1,50}$/D') &&
                    !C\contains(
                        keyset[
                            'FIRST_NAME',
                            'LAST_NAME',
                            'EMAIL',
                            'UNSUBSCRIBE_URL',
                        ],
                        $name,
                    ),
                'Invalid Resend template variable name',
            );
            invariant(
                $value is string
                    ? Regex\matches($value, re'/^.{0,2000}$/suD')
                    : $value >= -9007199254740991 && $value <= 9007199254740991,
                'Invalid Resend template variable value',
            );
        }
    }

    protected static function payload(
        \Hacklar\MailMessage $message,
    ): dict<string, mixed> {
        self::validateMetadata($message);
        $payload = dict[
            'to' => $message['to'],
            'subject' => $message['subject'],
            'text' => $message['text'],
        ];
        $fields = \HH\Shapes::toDict($message);
        foreach (
            vec['from', 'html', 'cc', 'bcc', 'reply_to', 'headers', 'tags'] as
                $field
        ) {
            $value = $fields[$field] ?? null;
            if ($value is nonnull) $payload[$field] = $value;
        }
        $files = vec[];
        foreach ($message['attachments'] ?? vec[] as $file) {
            $item = dict[
                'filename' => $file['name'],
                'content_type' => $file['type'],
                'content' => \base64_encode($file['bytes']),
            ];
            $cid = $file['cid'] ?? null;
            if ($cid is nonnull) $item['content_id'] = $cid;
            $files[] = $item;
        }
        if (!C\is_empty($files)) $payload['attachments'] = $files;
        return $payload;
    }
}
