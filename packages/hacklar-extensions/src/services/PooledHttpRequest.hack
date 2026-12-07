namespace Hacklar;

use type Illuminate\Http\Client\{PendingRequest, Response};

type PooledHttpOperation = (function(PendingRequest): Awaitable<Response>);

// Register work before creating an Awaitable so the pool controls when it starts.
final class PooledHttpRequest {
    private ?PooledHttpOperation $operation = null;

    public function __construct(private PendingRequest $request) {}

    public function using((function(PendingRequest): void) $configure): this {
        $configure($this->request);
        return $this;
    }

    public function dispatch(PooledHttpOperation $operation): void {
        invariant(
            $this->operation is null,
            'A pool entry already has a request',
        );
        $this->operation = $operation;
    }

    public function get(
        string $url,
        dict<string, string> $query = dict[],
    ): void {
        $this->dispatch($request ==> $request->get($url, $query));
    }

    public function head(
        string $url,
        ?dict<string, string> $query = null,
    ): void {
        $this->dispatch($request ==> $request->head($url, $query));
    }

    public function post(string $url, mixed $data = vec[]): void {
        $this->dispatch($request ==> $request->post($url, $data));
    }

    public function put(string $url, mixed $data = vec[]): void {
        $this->dispatch($request ==> $request->put($url, $data));
    }

    public function patch(string $url, mixed $data = vec[]): void {
        $this->dispatch($request ==> $request->patch($url, $data));
    }

    public function delete(string $url, mixed $data = vec[]): void {
        $this->dispatch($request ==> $request->delete($url, $data));
    }

    public function query(string $url, mixed $data = vec[]): void {
        $this->dispatch($request ==> $request->query($url, $data));
    }

    public function send(
        string $method,
        string $url,
        ?string $body = null,
    ): void {
        $this->dispatch($request ==> $request->send($method, $url, $body));
    }

    public function start(): (function(): Awaitable<Response>) {
        $operation = $this->operation;
        invariant($operation is nonnull, 'A pool entry needs an HTTP request');
        $request = clone $this->request;
        return () ==> $operation($request);
    }
}
