namespace Hacklar;

use namespace HH\Lib\{File, IO, Math, Regex, Str};
type ClientResponse = shape(
    'status' => int,
    'body' => string,
    ?'headers' => dict<string, vec<string>>,
    ?'reason' => string,
    ?'protocol_version' => string,
    ?'handler_stats' => dict<string, mixed>,
);

interface HttpClient {
    public function request(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Hacklar\ClientResponse>;
}

type StreamResponse = shape(
    'status' => int,
    'headers' => dict<string, vec<string>>,
    'body' => IO\CloseableReadHandle,
);

type AwsSigning = shape(
    'origin' => string,
    'region' => string,
    'service' => string,
    ?'access_key' => string,
    ?'secret' => string,
    ?'token' => string,
    ?'credentials' => \Hacklar\AwsCredentialChain,
);
