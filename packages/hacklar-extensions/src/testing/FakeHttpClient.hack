namespace Hacklar\Testing;

use namespace Hacklar;
use namespace HH\Lib\IO;
type SentRequest = shape(
    'method' => string,
    'url' => string,
    'headers' => dict<string, string>,
    'body' => ?string,
);

final class FakeHttpClient
    implements \Hacklar\HttpClient, \Hacklar\StreamingHttpClient {
    private vec<\Hacklar\Testing\SentRequest> $sent = vec[];
    public function __construct(
        private (function(
            \Hacklar\Testing\SentRequest,
        ): \Hacklar\ClientResponse) $respond,
        private ?(function(
            \Hacklar\Testing\SentRequest,
        ): \Hacklar\StreamResponse) $stream = null,
    ) {}
    public async function request(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Hacklar\ClientResponse> {
        return ($this->respond)($this->record($method, $url, $headers, $body));
    }
    public async function open(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Hacklar\StreamResponse> {
        $stream = $this->stream;
        if ($stream is nonnull)
            return $stream($this->record($method, $url, $headers, $body));
        $reply = await $this->request($method, $url, $headers, $body);
        return shape(
            'status' => $reply['status'],
            'headers' => $reply['headers'] ?? dict[],
            'body' => new IO\MemoryHandle($reply['body']),
        );
    }
    private function record(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): \Hacklar\Testing\SentRequest {
        $request = shape(
            'method' => $method,
            'url' => $url,
            'headers' => $headers,
            'body' => $body,
        );
        $this->sent[] = $request;
        return $request;
    }
    public function sent(): vec<\Hacklar\Testing\SentRequest> {
        return $this->sent;
    }
}
