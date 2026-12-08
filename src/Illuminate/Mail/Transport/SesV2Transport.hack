namespace Illuminate\Mail\Transport;

use namespace HH\Lib\{Dict, Regex, Str, Vec};
use type HackCompat\Mailer\SentMessage;
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mailer\Header\MetadataHeader;
use type HackCompat\Mailer\Transport\AbstractTransport;

/**
 * Laravel's SES v2 transport calls SendEmail with raw content through the
 * AWS SDK; here it posts the same JSON to the SES v2 API with an HTTP
 * client that signs the request. The sender is sent as
 * FromEmailAddress, the API's name for Laravel's Source.
 */
final class SesV2Transport extends AbstractTransport {
    // Create a new SES V2 transport instance.
    public function __construct(
        protected \Hacklar\HttpClient $ses,
        protected dict<string, mixed> $options = dict[],
        private string $endpoint = 'https://email.us-east-1.amazonaws.com',
    ) {}

    <<__Override>>
    protected async function doSend(SentMessage $message): Awaitable<void> {
        $options = $this->options;
        $listManagementOptions = $this->listManagementOptions($message);
        if ($listManagementOptions is nonnull)
            $options['ListManagementOptions'] = $listManagementOptions;
        $tenantName = $this->tenantName($message);
        if ($tenantName is nonnull) $options['TenantName'] = $tenantName;
        $tags = vec[];
        foreach (
            $message->getOriginalMessage()->getHeaders()->all() as $header
        ) {
            if ($header is MetadataHeader)
                $tags[] = dict[
                    'Name' => $header->getKey(),
                    'Value' => $header->getValue(),
                ];
        }
        if ($tags !== vec[]) {
            $existing = $options['EmailTags'] ?? vec[];
            $options['EmailTags'] =
                Vec\concat($existing is vec<_> ? $existing : vec[], $tags);
        }
        $payload = Dict\merge($options, dict[
            'FromEmailAddress' =>
                $message->getEnvelope()->getSender()->toString(),
            'Destination' => dict[
                'ToAddresses' => Vec\map(
                    $message->getEnvelope()->getRecipients(),
                    $address ==> $address->toString(),
                ),
            ],
            'Content' => dict[
                'Raw' => dict['Data' => \base64_encode($message->toString())],
            ],
        ]);
        try {
            $response = await $this->ses->request(
                'POST',
                Str\trim_right($this->endpoint, '/').
                '/v2/email/outbound-emails',
                dict['Content-Type' => 'application/json'],
                \json_encode($payload) as string,
            );
        } catch (\Exception $e) {
            throw new TransportException(
                Str\format(
                    'Request to AWS SES V2 API failed. Reason: %s.',
                    $e->getMessage(),
                ),
                (int)$e->getCode(),
                $e,
            );
        }
        $result =
            \json_decode($response['body'], true, 512, \JSON_FB_HACK_ARRAYS);
        $result = $result is dict<_, _> ? $result : dict[];
        if ($response['status'] < 200 || $response['status'] >= 300) {
            $reason = $result['message'] ?? $result['Message'] ?? null;
            throw new TransportException(
                Str\format(
                    'Request to AWS SES V2 API failed. Reason: %s.',
                    $reason is string
                        ? $reason
                        : 'HTTP '.(string)$response['status'],
                ),
                $response['status'],
            );
        }
        $messageId = $result['MessageId'] ?? null;
        $messageId = $messageId is string ? $messageId : '';
        $headers = $message->getOriginalMessage()->getHeaders();
        $headers->addHeader('X-Message-ID', $messageId);
        $headers->addHeader('X-SES-Message-ID', $messageId);
    }

    // Extract the SES list management options, if applicable.
    protected function listManagementOptions(
        SentMessage $message,
    ): ?dict<string, string> {
        $header = $message->getOriginalMessage()
            ->getHeaders()
            ->get('X-SES-LIST-MANAGEMENT-OPTIONS');
        if ($header is null) return null;
        $options = Regex\first_match(
            $header->getBodyAsString(),
            re'/^(contactListName=)*(?<ContactListName>[^;]+)(;\s?topicName=(?<TopicName>.+))?$/ix',
        );
        if ($options is null) return null;
        $groups = Shapes::toDict($options);
        $result = dict['ContactListName' => $options['ContactListName']];
        // PCRE leaves out a trailing group that did not match.
        /* HAKANA_IGNORE[RedundantNonnullEntryCheck] PCRE omits it. */
        $topic = $groups['TopicName'] ?? null;
        if ($topic is string && $topic !== '') $result['TopicName'] = $topic;
        return $result;
    }

    // Extract the SES tenant name, if applicable.
    protected function tenantName(SentMessage $message): ?string {
        $header = $message->getOriginalMessage()
            ->getHeaders()
            ->get('X-SES-TENANT-NAME');
        if ($header is null) return null;
        $name = $header->getBodyAsString();
        return $name === '' ? null : $name;
    }

    // Get the HTTP client used by the transport.
    public function ses(): \Hacklar\HttpClient {
        return $this->ses;
    }

    // Get the transmission options being used by the transport.
    public function getOptions(): dict<string, mixed> {
        return $this->options;
    }

    // Set the transmission options being used by the transport.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setOptions(
        dict<string, mixed> $options,
    ): dict<string, mixed> {
        $this->options = $options;
        return $options;
    }

    // The SES endpoint the transport posts to.
    public function endpoint(): string {
        return $this->endpoint;
    }

    <<__Override>>
    public function __toString(): string {
        return 'ses-v2';
    }
}
