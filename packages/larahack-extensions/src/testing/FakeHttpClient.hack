namespace Lara\Testing;

use namespace Lara;
use namespace HH\Lib\IO;
type SentRequest = shape(
    'method' => string,
    'url' => string,
    'headers' => dict<string, string>,
    'body' => ?string,
);

final class FakeHttpClient
    implements \Lara\HttpClient, \Lara\StreamingHttpClient {
    private vec<\Lara\Testing\SentRequest> $sent = vec[];
    public function __construct(
        private (function(
            \Lara\Testing\SentRequest,
        ): \Lara\ClientResponse) $respond,
        private ?(function(
            \Lara\Testing\SentRequest,
        ): \Lara\StreamResponse) $stream = null,
    ) {}
    public async function request(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Lara\ClientResponse> {
        return ($this->respond)($this->record($method, $url, $headers, $body));
    }
    public async function open(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Lara\StreamResponse> {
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
    ): \Lara\Testing\SentRequest {
        $request = shape(
            'method' => $method,
            'url' => $url,
            'headers' => $headers,
            'body' => $body,
        );
        $this->sent[] = $request;
        return $request;
    }
    public function sent(): vec<\Lara\Testing\SentRequest> {
        return $this->sent;
    }
}
