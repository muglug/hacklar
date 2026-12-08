namespace HackCompat\Broadcasting;

use namespace HH\Lib\Str;

// The Ably client's options: the REST API origin (Ably's own by default).
type AblyOptions = shape(
    ?'host' => string,
    ?'port' => int,
    ?'scheme' => string,
);

/**
 * The parts of the Ably PHP SDK (ably/ably-php's AblyRest and the newer
 * PubSubHttpClient) that Laravel's Ably broadcasters use, over the Ably
 * REST API: key() is the API key ("<public>:<private>") the broadcaster
 * signs subscriptions with, and publish() posts a message to a channel
 * with basic authentication. Throws AblyException on a non-2xx reply.
 * [Ably REST API](https://ably.com/docs/api/rest-api#publish)
 */
final class Ably {
    public function __construct(
        private string $key,
        private AblyOptions $options = shape(),
        private ?\Hacklar\HttpClient $client = null,
    ) {}

    // The API key, as the SDK's $ably->options->key.
    public function key(): string {
        return $this->key;
    }

    // Publish a message named $name with $data on $channel; a connection
    // key excludes that connection from delivery.
    public async function publish(
        string $channel,
        string $name,
        mixed $data,
        ?string $connectionKey = null,
    ): Awaitable<void> {
        $message = dict['name' => $name, 'data' => $data];
        if ($connectionKey is nonnull)
            $message['connectionKey'] = $connectionKey;
        $client = $this->client ?? new \Hacklar\CurlClient();
        $reply = await $client->request(
            'POST',
            $this->baseUrl().'/channels/'.\rawurlencode($channel).'/messages',
            dict[
                'Authorization' => 'Basic '.\base64_encode($this->key),
                'Content-Type' => 'application/json',
            ],
            \json_encode($message) as string,
        );
        if ($reply['status'] < 200 || $reply['status'] >= 300)
            throw new AblyException(
                'Ably returned HTTP '.(string)$reply['status'],
                $reply['status'],
            );
    }

    private function baseUrl(): string {
        $options = $this->options;
        $port = $options['port'] ?? null;
        return ($options['scheme'] ?? 'https').
            '://'.
            Str\trim_right($options['host'] ?? 'rest.ably.io', '/').
            ($port is null ? '' : ':'.(string)$port);
    }
}
