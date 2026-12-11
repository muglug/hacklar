namespace Hacklar;

use namespace HH\Lib\IO;
use type Illuminate\Http\Client\{ConnectionException, Request, Response};
use type Illuminate\Http\Client\Events\{
    ConnectionFailed,
    RequestSending,
    ResponseReceived,
};

final class FactoryHttpClient
    implements DeadlineHttpClient, StreamingHttpClient, ConfigurableHttpClient {
    private dict<arraykey, mixed> $attributes = dict[];

    public function __construct(
        private HttpClient $client,
        private (function(Request): Awaitable<?Response>) $resolve,
        private (function(Request, ?Response): void) $record,
        private ?\Illuminate\Events\Dispatcher<
            \Illuminate\Http\Client\HttpClientEvent,
        > $events = null,
    ) {}

    // Laravel's PendingRequest dispatches these around each transfer.
    private async function dispatch(
        \Illuminate\Http\Client\HttpClientEvent $event,
    ): Awaitable<void> {
        await $this->events?->dispatch($event);
    }

    public function withDeadline(HttpDeadline $deadline): this {
        $client = $this->client;
        if (!($client is DeadlineHttpClient)) return $this;
        $copy = clone $this;
        $copy->client = $client->withDeadline($deadline);
        return $copy;
    }

    // The factory's fakes match on the Illuminate\Http\Client\Request,
    // which this transport rebuilds from the method, URL, headers and body,
    // so MiddlewareHttpClient hands down the attributes set with
    // withAttributes(), as Guzzle passes its request options to the fake
    // handler.
    public function withRequestAttributes(
        dict<arraykey, mixed> $attributes,
    ): this {
        $copy = clone $this;
        $copy->attributes = $attributes;
        return $copy;
    }

    private function newRequest(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Request {
        $request = new Request($method, $url, $headers, $body);
        return $this->attributes === dict[]
            ? $request
            : $request->setRequestAttributes($this->attributes);
    }

    public function withTransportOptions(HttpTransportOptions $options): this {
        $client = $this->client;
        if (!($client is ConfigurableHttpClient)) return $this;
        $copy = clone $this;
        $copy->client = $client->withTransportOptions($options);
        return $copy;
    }

    public async function request(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<ClientResponse> {
        $request = $this->newRequest($method, $url, $headers, $body);
        await $this->dispatch(new RequestSending($request));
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
            await $this->dispatch(new ConnectionFailed($request, $failure));
            throw $failure;
        }
        $response = new Response($reply, $url);
        ($this->record)($request, $response);
        await $this->dispatch(new ResponseReceived($request, $response));
        return $reply;
    }

    public async function open(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<StreamResponse> {
        $request = $this->newRequest($method, $url, $headers, $body);
        await $this->dispatch(new RequestSending($request));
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
            await $this->dispatch(new ConnectionFailed($request, $failure));
            throw $failure;
        }
        try {
            $response = new Response($description, $url);
            ($this->record)($request, $response);
            await $this->dispatch(new ResponseReceived($request, $response));
            return $reply;
        } catch (\Throwable $error) {
            $reply['body']->close();
            throw $error;
        }
    }

}
