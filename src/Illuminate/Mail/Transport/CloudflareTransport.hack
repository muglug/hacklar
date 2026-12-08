namespace Illuminate\Mail\Transport;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HackCompat\Mailer\{Envelope, SentMessage};
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mailer\Transport\AbstractTransport;
use type HackCompat\Mime\{Address, Email};

// Laravel's Cloudflare Email Sending transport, over an HTTP client.
final class CloudflareTransport extends AbstractTransport {
    protected \Hacklar\HttpClient $client;

    // Create a new Cloudflare transport instance.
    public function __construct(
        protected string $accountId,
        protected string $key,
        ?\Hacklar\HttpClient $client = null,
    ) {
        $this->client = $client ?? new \Hacklar\CurlClient();
    }

    <<__Override>>
    protected async function doSend(SentMessage $message): Awaitable<void> {
        try {
            $response = await $this->client->request(
                'POST',
                Str\format(
                    'https://api.cloudflare.com/client/v4/accounts/%s/email/sending/send',
                    $this->accountId,
                ),
                dict[
                    'Authorization' => 'Bearer '.$this->key,
                    'Accept' => 'application/json',
                    'Content-Type' => 'application/json',
                ],
                \json_encode($this->getPayload($message)) as string,
            );
            $result = self::decode($response['body']);
        } catch (\Exception $exception) {
            throw new TransportException(
                Str\format(
                    'Request to Cloudflare API failed. Reason: %s.',
                    $exception->getMessage(),
                ),
                (int)$exception->getCode(),
                $exception,
            );
        }
        if ($response['status'] !== 200) {
            $reason = null;
            if ($result is dict<_, _>) {
                $errors = $result['errors'] ?? null;
                $first = $errors is vec<_> ? C\first($errors) : null;
                $reason =
                    $first is dict<_, _> ? ($first['message'] ?? null) : null;
            }
            throw new TransportException(
                $reason is string ? $reason : 'Unknown error',
                $response['status'],
            );
        }
    }

    // Get the payload for the Cloudflare API.
    protected function getPayload(SentMessage $message): dict<string, mixed> {
        $email = $message->getOriginalMessage();
        $envelope = $message->getEnvelope();
        $replyTo = C\first($email->getReplyTo());
        return Dict\filter(
            dict[
                'from' => $this->formatAddress($envelope->getSender()),
                'to' => $this->stringifyAddresses(
                    $this->getRecipients($email, $envelope),
                ),
                'cc' => $this->stringifyAddresses($email->getCc()),
                'bcc' => $this->stringifyAddresses($email->getBcc()),
                'reply_to' =>
                    $replyTo is null ? null : $this->formatAddress($replyTo),
                'subject' => $email->getSubject(),
                'html' => $email->getHtmlBody(),
                'text' => $email->getTextBody(),
                'headers' => $this->getCustomHeaders($email),
                'attachments' => $this->getAttachments($email),
            ],
            $value ==> $value is nonnull &&
                $value !== vec[] &&
                $value !== dict[] &&
                $value !== '',
        );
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

    // Get the custom headers for the Cloudflare API.
    protected function getCustomHeaders(Email $email): dict<string, string> {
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
        return $headers;
    }

    // Get the attachments for the Cloudflare API.
    protected function getAttachments(
        Email $email,
    ): vec<dict<string, ?string>> {
        $attachments = vec[];
        foreach ($email->getAttachments() as $attachment) {
            $headers = $attachment->getPreparedHeaders();
            $disposition =
                $headers->getHeaderBody('Content-Disposition') ?? 'attachment';
            $filename =
                $headers->getHeaderParameter('Content-Disposition', 'filename');
            $item = dict[
                'content' =>
                    Str\replace($attachment->bodyToString(), "\r\n", ''),
                'filename' => $filename,
                'type' => $headers->getHeaderBody('Content-Type'),
                'disposition' => $disposition,
            ];
            if ($disposition === 'inline')
                $item['content_id'] = $attachment->hasContentId()
                    ? $attachment->getContentId()
                    : $filename;
            $attachments[] = $item;
        }
        return $attachments;
    }

    // Format an address for the Cloudflare API.
    protected function formatAddress(Address $address): mixed {
        if ($address->getName() !== '')
            return dict[
                'name' => $address->getName(),
                'address' => $address->getAddress(),
            ];
        return $address->getAddress();
    }

    // Get the addresses as strings.
    protected function stringifyAddresses(
        vec<Address> $addresses,
    ): vec<string> {
        return Vec\map($addresses, $address ==> $address->getAddress());
    }

    <<__Override>>
    public function __toString(): string {
        return 'cloudflare';
    }

    private static function decode(string $body): mixed {
        return \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS);
    }
}
