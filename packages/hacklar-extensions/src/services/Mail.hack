namespace Hacklar;

use namespace HH\Lib\{C, Dict, Regex, SecureRandom, Str};
interface Mailer extends \Hacklar\NotificationChannel {
    public function deliver(\Hacklar\MailMessage $message): Awaitable<void>;
}

type MailAttachment = shape(
    'name' => string,
    'bytes' => string,
    'type' => string,
    ?'cid' => string,
);

case type ResendTemplateValue = string | int | float;
type ResendTemplate = shape(
    'id' => string,
    ?'variables' => dict<string, \Hacklar\ResendTemplateValue>,
);

type MailMessage = shape(
    'to' => vec<string>,
    'subject' => string,
    'text' => string,
    ?'from' => string,
    ?'html' => string,
    ?'cc' => vec<string>,
    ?'bcc' => vec<string>,
    ?'reply_to' => vec<string>,
    ?'attachments' => vec<\Hacklar\MailAttachment>,
    ?'headers' => dict<string, string>,
    ?'tags' => dict<string, string>,
    ?'resend_template' => \Hacklar\ResendTemplate,
);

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

final class FileMailer extends \Hacklar\MessageMailer {
    public function __construct(
        private \Illuminate\Filesystem\LocalFilesystemAdapter $disk,
    ) {}
    <<__Override>>
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        $payload = self::payload($message);
        $template = $message['resend_template'] ?? null;
        if ($template is nonnull) $payload['resend_template'] = $template;
        if (C\count($message['to']) === 1) $payload['to'] = $message['to'][0];
        $id = SecureRandom\string(32, '0123456789abcdef');
        $this->disk->put($id.'.json', \json_encode($payload) as string);
    }
}

final class ResendMailer extends \Hacklar\MessageMailer {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $key,
        private string $from,
    ) {}
    <<__Override>>
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        $payload = self::payload($message);
        $from = $message['from'] ?? $this->from;
        $template = $message['resend_template'] ?? null;
        if ($from !== '' || $template is null) $payload['from'] = $from;
        if ($template is nonnull) {
            unset($payload['text']);
            unset($payload['html']);
            if ($message['subject'] === '') unset($payload['subject']);
            $variables = $template['variables'] ?? dict[];
            $payload['template'] = C\is_empty($variables)
                ? dict['id' => $template['id']]
                : dict['id' => $template['id'], 'variables' => $variables];
        }
        $tags = $message['tags'] ?? dict[];
        if (C\is_empty($tags)) unset($payload['tags']);
        else
            $payload['tags'] = vec(Dict\map_with_key(
                $tags,
                ($name, $value) ==> dict['name' => $name, 'value' => $value],
            ));
        $response = await $this->http->request(
            'POST',
            'https://api.resend.com/emails',
            dict[
                'Authorization' => 'Bearer '.$this->key,
                'Content-Type' => 'application/json',
            ],
            \json_encode($payload) as string,
        );
        invariant(
            $response['status'] >= 200 && $response['status'] < 300,
            'Mail service returned HTTP %d',
            $response['status'],
        );
    }
}

final class SesMailer extends \Hacklar\MessageMailer {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $endpoint,
        private string $from,
    ) {}
    <<__Override>>
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        self::validateMetadata($message);
        invariant(
            ($message['resend_template'] ?? null) is null,
            'Resend templates require the Resend mailer',
        );
        $body = dict[
            'Text' => dict['Data' => $message['text'], 'Charset' => 'UTF-8'],
        ];
        $html = $message['html'] ?? null;
        if ($html is nonnull)
            $body['Html'] = dict['Data' => $html, 'Charset' => 'UTF-8'];
        $simple = dict[
            'Body' => $body,
            'Subject' =>
                dict['Data' => $message['subject'], 'Charset' => 'UTF-8'],
        ];
        $files = vec[];
        foreach ($message['attachments'] ?? vec[] as $file) {
            $cid = $file['cid'] ?? null;
            $item = dict[
                'FileName' => $file['name'],
                'ContentType' => $file['type'],
                'RawContent' => \base64_encode($file['bytes']),
                'ContentTransferEncoding' => 'BASE64',
                'ContentDisposition' => $cid is null ? 'ATTACHMENT' : 'INLINE',
            ];
            if ($cid is nonnull) $item['ContentId'] = $cid;
            $files[] = $item;
        }
        if (!C\is_empty($files)) $simple['Attachments'] = $files;
        $headers = $message['headers'] ?? dict[];
        invariant(
            C\count($headers) <= 15,
            'SES supports at most 15 custom headers',
        );
        if (!C\is_empty($headers))
            $simple['Headers'] = vec(Dict\map_with_key(
                $headers,
                ($name, $value) ==> dict['Name' => $name, 'Value' => $value],
            ));
        $payload = dict[
            'FromEmailAddress' => $message['from'] ?? $this->from,
            'Destination' => dict[
                'ToAddresses' => $message['to'],
                'CcAddresses' => $message['cc'] ?? vec[],
                'BccAddresses' => $message['bcc'] ?? vec[],
            ],
            'Content' => dict['Simple' => $simple],
            'ReplyToAddresses' => $message['reply_to'] ?? vec[],
        ];
        $tags = $message['tags'] ?? dict[];
        if (!C\is_empty($tags))
            $payload['EmailTags'] = vec(Dict\map_with_key(
                $tags,
                ($name, $value) ==> dict['Name' => $name, 'Value' => $value],
            ));
        $reply = await $this->http->request(
            'POST',
            $this->endpoint.'/v2/email/outbound-emails',
            dict['Content-Type' => 'application/json'],
            \json_encode($payload) as string,
        );
        invariant(
            $reply['status'] >= 200 && $reply['status'] < 300,
            'SES returned HTTP %d',
            $reply['status'],
        );
    }
}

final class FailoverMailer extends \Hacklar\MessageMailer {
    public function __construct(private vec<\Hacklar\Mailer> $mailers) {
        invariant(!C\is_empty($mailers), 'At least one transport is required');
    }
    <<__Override>>
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        foreach ($this->mailers as $i => $mailer) {
            try {
                await $mailer->deliver($message);
                return;
            } catch (\Exception $failure) {
                if ($i + 1 === C\count($this->mailers)) throw $failure;
            }
        }
    }
}
