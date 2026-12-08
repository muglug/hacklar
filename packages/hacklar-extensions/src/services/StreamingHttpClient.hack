namespace Hacklar;

interface StreamingHttpClient {
    public function open(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Hacklar\StreamResponse>;
}
