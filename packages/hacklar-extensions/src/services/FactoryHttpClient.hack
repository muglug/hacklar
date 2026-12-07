namespace Hacklar;

use namespace HH\Lib\IO;
use type Illuminate\Http\Client\{ConnectionException, Request, Response};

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
        try {
            $fake = await ($this->resolve)($request);
            if ($fake is nonnull) {
                $reply = await $fake->bufferedTransfer();
            } else {
                $reply = await $this->client
                    ->request($method, $url, $headers, $body);
            }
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
        try {
            $fake = await ($this->resolve)($request);
            if ($fake is nonnull) {
                $description = $fake->transfer();
                $reply = shape(
                    'status' => $fake->status(),
                    'headers' => $fake->headers(),
                    'body' => $fake->streamHandle() ??
                        new IO\MemoryHandle($fake->body()),
                );
            } else {
                $reply = await HttpStreams::open(
                    $this->client,
                    $method,
                    $url,
                    $headers,
                    $body,
                );
                $description = shape(
                    'status' => $reply['status'],
                    'headers' => $reply['headers'],
                    'body' => '',
                );
            }
        } catch (ConnectionException $failure) {
            ($this->record)($request, null);
            throw $failure;
        }
        try {
            ($this->record)($request, new Response($description, $url));
            return $reply;
        } catch (\Throwable $error) {
            $reply['body']->close();
            throw $error;
        }
    }

}
