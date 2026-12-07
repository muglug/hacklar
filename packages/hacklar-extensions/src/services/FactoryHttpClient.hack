namespace Hacklar;

use namespace HH\Lib\IO;
use type Hacklar\Http\Client\{ConnectionException, Request, Response};

final class FactoryHttpClient
    implements DeadlineHttpClient, StreamingHttpClient {
    public function __construct(
        private HttpClient $client,
        private (function(Request): Awaitable<?Response>) $resolve,
        private (function(Request, ?Response): void) $record,
    ) {}

    public function withDeadline(HttpDeadline $deadline): this {
        $client = $this->client;
        if (!($client is DeadlineHttpClient)) return $this;
        $copy = clone $this;
        $copy->client = $client->withDeadline($deadline);
        return $copy;
    }

    public async function request(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<ClientResponse> {
        $request = new Request($method, $url, $headers, $body);
        $fake = await $this->fake($request);
        if ($fake is nonnull) return self::responseShape($fake);
        try {
            $reply = await $this->client
                ->request($method, $url, $headers, $body);
        } catch (ConnectionException $failure) {
            ($this->record)($request, null);
            throw $failure;
        }
        ($this->record)($request, new Response($reply, $url));
        return $reply;
    }

    public async function open(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<StreamResponse> {
        $request = new Request($method, $url, $headers, $body);
        $fake = await $this->fake($request);
        if ($fake is nonnull)
            return shape(
                'status' => $fake->status(),
                'headers' => $fake->headers(),
                'body' => new IO\MemoryHandle($fake->body()),
            );
        try {
            $reply = await HttpStreams::open(
                $this->client,
                $method,
                $url,
                $headers,
                $body,
            );
        } catch (ConnectionException $failure) {
            ($this->record)($request, null);
            throw $failure;
        }
        try {
            ($this->record)($request, new Response(
                shape(
                    'status' => $reply['status'],
                    'headers' => $reply['headers'],
                    'body' => '',
                ),
                $url,
            ));
            return $reply;
        } catch (\Throwable $error) {
            $reply['body']->close();
            throw $error;
        }
    }

    private async function fake(Request $request): Awaitable<?Response> {
        try {
            $reply = await ($this->resolve)($request);
        } catch (ConnectionException $failure) {
            ($this->record)($request, null);
            throw $failure;
        }
        if ($reply is nonnull)
            ($this->record)(
                $request,
                new Response(self::responseShape($reply), $request->url()),
            );
        return $reply;
    }

    private static function responseShape(Response $response): ClientResponse {
        return shape(
            'status' => $response->status(),
            'body' => $response->body(),
            'headers' => $response->headers(),
            'reason' => $response->reason(),
            'protocol_version' => $response->getProtocolVersion(),
            'handler_stats' => $response->handlerStats(),
        );
    }
}
