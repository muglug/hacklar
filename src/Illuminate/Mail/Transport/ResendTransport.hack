namespace Illuminate\Mail\Transport;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Mailer\{Envelope, SentMessage};
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mailer\Transport\AbstractTransport;
use type HackCompat\Mime\{Address, Email};

/**
 * Laravel's Resend transport. Laravel calls the resend-php client; here
 * the transport posts the same payload to the Resend API with an HTTP
 * client and the API key.
 */
final class ResendTransport extends AbstractTransport {
    // Create a new Resend transport instance.
    public function __construct(
        protected \Hacklar\HttpClient $resend,
        private string $key,
        private string $baseUrl = 'https://api.resend.com',
    ) {}

    <<__Override>>
    protected async function doSend(SentMessage $message): Awaitable<void> {
        $email = $message->getOriginalMessage();
        $envelope = $message->getEnvelope();
        $headers = dict[];
        $headersToBypass = keyset[
            'from',
            'to',
            'cc',
            'bcc',
            'reply-to',
            'sender',
            'subject',
            'content-type',
        ];
        foreach ($email->getHeaders()->all() as $header) {
            if (
                C\contains_key(
                    $headersToBypass,
                    Str\lowercase($header->getName()),
                )
            )
                continue;
            $headers[$header->getName()] = $header->getBodyAsString();
        }
        $attachments = vec[];
        foreach ($email->getAttachments() as $attachment) {
            $attachmentHeaders = $attachment->getPreparedHeaders();
            $contentType =
                $attachmentHeaders->getHeaderBody('Content-Type') ?? '';
            $disposition =
                $attachmentHeaders->getHeaderBody('Content-Disposition');
            $filename = $attachmentHeaders->getHeaderParameter(
                'Content-Disposition',
                'filename',
            );
            $content = $contentType === 'text/calendar'
                ? $attachment->getBody()
                : Str\replace($attachment->bodyToString(), "\r\n", '');
            $item = dict[
                'content_type' => $contentType,
                'content' => $content,
                'filename' => $filename,
            ];
            if ($disposition === 'inline')
                $item['content_id'] = $attachment->hasContentId()
                    ? $attachment->getContentId()
                    : $filename;
            $attachments[] = $item;
        }
        $payload = dict[
            'from' => $envelope->getSender()->toString(),
            'to' => self::stringifyAddresses(
                $this->getRecipients($email, $envelope),
            ),
            'cc' => self::stringifyAddresses($email->getCc()),
            'bcc' => self::stringifyAddresses($email->getBcc()),
            'reply_to' => self::stringifyAddresses($email->getReplyTo()),
            'headers' => $headers,
            'subject' => $email->getSubject(),
            'html' => $email->getHtmlBody(),
            'text' => $email->getTextBody(),
            'attachments' => $attachments,
        ];
        try {
            $response = await $this->resend->request(
                'POST',
                $this->baseUrl.'/emails',
                dict[
                    'Authorization' => 'Bearer '.$this->key,
                    'Content-Type' => 'application/json',
                ],
                \json_encode($payload) as string,
            );
            $result = self::decode($response['body']);
            if ($response['status'] < 200 || $response['status'] >= 300) {
                $reason = $result['message'] ?? null;
                throw new \Exception(
                    $reason is string
                        ? $reason
                        : 'HTTP '.(string)$response['status'],
                );
            }
        } catch (\Exception $exception) {
            throw new TransportException(
                Str\format(
                    'Request to Resend API failed. Reason: %s.',
                    $exception->getMessage(),
                ),
                (int)$exception->getCode(),
                $exception,
            );
        }
        $messageId = $result['id'] ?? null;
        if ($messageId is string) {
            $message->setMessageId($messageId);
            $email->getHeaders()->addHeader('X-Resend-Email-ID', $messageId);
        }
    }

    // Get the recipients without CC or BCC.
    protected function getRecipients(
        Email $email,
        Envelope $envelope,
    ): vec<Address> {
        $copied = keyset[];
        foreach (Vec\concat($email->getCc(), $email->getBcc()) as $address)
            $copied[] = $address->getAddress();
        return Vec\filter(
            $envelope->getRecipients(),
            $address ==> !C\contains_key($copied, $address->getAddress()),
        );
    }

    private static function stringifyAddresses(
        vec<Address> $addresses,
    ): vec<string> {
        return Vec\map($addresses, $address ==> $address->toString());
    }

    private static function decode(string $body): dict<arraykey, mixed> {
        $decoded = \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS);
        return $decoded is dict<_, _> ? $decoded : dict[];
    }

    <<__Override>>
    public function __toString(): string {
        return 'resend';
    }
}
