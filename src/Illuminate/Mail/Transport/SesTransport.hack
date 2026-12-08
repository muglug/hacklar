namespace Illuminate\Mail\Transport;

use namespace HH\Lib\{Dict, Regex, Str, Vec};
use type HackCompat\Mailer\SentMessage;
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mailer\Header\MetadataHeader;
use type HackCompat\Mailer\Transport\AbstractTransport;

/**
 * Laravel's SES transport calls SendRawEmail through the AWS SDK; here it
 * posts the same query to the SES endpoint with an HTTP client, which
 * signs the request (Hacklar\CurlClient with AWS signing).
 */
final class SesTransport extends AbstractTransport {
    // Create a new SES transport instance.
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
            $existing = $options['Tags'] ?? vec[];
            $options['Tags'] =
                Vec\concat($existing is vec<_> ? $existing : vec[], $tags);
        }
        $parameters = Dict\merge($options, dict[
            'Source' => $message->getEnvelope()->getSender()->toString(),
            'Destinations' => Vec\map(
                $message->getEnvelope()->getRecipients(),
                $address ==> $address->toString(),
            ),
            'RawMessage' =>
                dict['Data' => \base64_encode($message->toString())],
        ]);
        $query = dict['Action' => 'SendRawEmail', 'Version' => '2010-12-01'];
        self::flatten($parameters, '', inout $query);
        try {
            $response = await $this->ses->request(
                'POST',
                Str\trim_right($this->endpoint, '/').'/',
                dict['Content-Type' => 'application/x-www-form-urlencoded'],
                \http_build_query($query, '', '&', \PHP_QUERY_RFC3986),
            );
        } catch (\Exception $e) {
            throw new TransportException(
                Str\format(
                    'Request to AWS SES API failed. Reason: %s.',
                    $e->getMessage(),
                ),
                (int)$e->getCode(),
                $e,
            );
        }
        if ($response['status'] < 200 || $response['status'] >= 300) {
            $error = Regex\first_match(
                $response['body'],
                re'#<Message>(.*?)</Message>#s',
            );
            throw new TransportException(
                Str\format(
                    'Request to AWS SES API failed. Reason: %s.',
                    $error is null
                        ? 'HTTP '.(string)$response['status']
                        : \html_entity_decode($error[1]),
                ),
                $response['status'],
            );
        }
        $id = Regex\first_match(
            $response['body'],
            re'#<MessageId>([^<]+)</MessageId>#',
        );
        $messageId = $id is null ? '' : $id[1];
        $headers = $message->getOriginalMessage()->getHeaders();
        $headers->addHeader('X-Message-ID', $messageId);
        $headers->addHeader('X-SES-Message-ID', $messageId);
    }

    // AWS query parameters: nested keys join with dots, lists number
    // their members from 1.
    private static function flatten(
        mixed $value,
        string $prefix,
        inout dict<string, string> $query,
    ): void {
        if ($value is vec<_>) {
            foreach ($value as $i => $item)
                self::flatten(
                    $item,
                    $prefix.'.member.'.(string)($i + 1),
                    inout $query,
                );
        } else if ($value is dict<_, _>) {
            foreach ($value as $key => $item)
                self::flatten(
                    $item,
                    $prefix === '' ? (string)$key : $prefix.'.'.(string)$key,
                    inout $query,
                );
        } else if ($value is bool) {
            $query[$prefix] = $value ? 'true' : 'false';
        } else if ($value is arraykey || $value is float) {
            $query[$prefix] = (string)$value;
        }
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
        return 'ses';
    }
}
