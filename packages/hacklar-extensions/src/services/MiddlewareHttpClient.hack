namespace Hacklar;

use namespace HH\Lib\{IO, Vec};
use type HH\Lib\Ref;
use type Illuminate\Http\Client\{
    ClientMiddleware,
    ClientRequestHandler,
    ClientRequestMapper,
    ClientResponseMapper,
    Request,
    Response,
};

final class MiddlewareHttpClient implements HttpClient, StreamingHttpClient {
    private ?Request $sent = null;

    public function __construct(
        private HttpClient $client,
        private vec<ClientMiddleware> $middleware,
    ) {}

    public static function mapRequest(
        ClientRequestMapper $map,
    ): ClientMiddleware {
        return (Request $request, ClientRequestHandler $next) ==>
            $next($map($request));
    }

    public static function mapResponse(
        ClientResponseMapper $map,
    ): ClientMiddleware {
        return async (Request $request, ClientRequestHandler $next) ==> {
            $response = await $next($request);
            return $map($response);
        };
    }

    public function sentRequest(): ?Request {
        return $this->sent;
    }

    public async function request(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<ClientResponse> {
        $response = await $this->exchange(
            new Request($method, $url, $headers, $body),
            false,
        );
        return await $response->bufferedTransfer();
    }

    public async function open(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<StreamResponse> {
        $response = await $this->exchange(
            new Request($method, $url, $headers, $body),
            true,
        );
        return shape(
            'status' => $response->status(),
            'headers' => $response->headers(),
            'body' => $response->streamHandle() ??
                new IO\MemoryHandle($response->body()),
        );
    }

    private async function exchange(
        Request $original,
        bool $stream,
    ): Awaitable<Response> {
        $opened = new Ref<vec<OwnedHttpBody>>(vec[]);
        $transferred = false;
        $handler = async (Request $request) ==> {
            $this->sent = $request;
            list($headers, $body) = $request->transfer();
            $method = $request->method();
            $url = $request->url();
            $client = $this->client;
            $attributes = $request->attributes();
            if ($attributes !== dict[] && $client is FactoryHttpClient)
                $client = $client->withRequestAttributes($attributes);
            if ($stream) {
                $reply = await HttpStreams::open(
                    $client,
                    $method,
                    $url,
                    $headers,
                    $body,
                );
                $owned = new OwnedHttpBody($reply['body']);
                $opened->value[] = $owned;
                $reply['body'] = $owned;
                return Response::fromStream($reply, $url);
            }
            $reply = await $client->request($method, $url, $headers, $body);
            return new Response($reply, $url);
        };
        foreach (Vec\reverse($this->middleware) as $middleware) {
            $next = $handler;
            $handler = (Request $request) ==> $middleware($request, $next);
        }
        try {
            $response = await $handler($original);
            $chosen = $response->streamHandle();
            if ($chosen is nonnull && $opened->value !== vec[]) {
                // A transformed stream may read from one of the original bodies.
                $response = $response->withStream(
                    new OwnedHttpBody($chosen, $opened->value),
                );
                $transferred = true;
            }
            return $response;
        } finally {
            if (!$transferred)
                foreach ($opened->value as $body)
                    $body->close();
        }
    }
}
