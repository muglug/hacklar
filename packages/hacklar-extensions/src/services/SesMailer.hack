namespace Hacklar;

use namespace HH\Lib\{C, Dict};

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
