namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Dict};
use type HH\Lib\Ref;
use type Hacklar\{PooledHttpRequest};
use type Laravel\Task\Tasks;

case type PoolResult = Response | \Throwable;
type PoolResults = dict<arraykey, PoolResult>;
type PoolObserver = (function(arraykey, PoolResult): void);

<<__Sealed(Batch::class)>>
class Pool {
    private Factory $factory;
    private dict<arraykey, PooledHttpRequest> $requests = dict[];
    private int $next = 0;

    public function __construct(?Factory $factory = null) {
        $this->factory = $factory ?? new Factory();
    }

    public function newRequest(): PooledHttpRequest {
        $this->assertCanRegister();
        $key = $this->next;
        $this->next++;
        $request = $this->asyncRequest();
        $this->requests[$key] = $request;
        return $request;
    }

    public function as(string $key): PooledHttpRequest {
        $this->assertCanRegister();
        $request = $this->asyncRequest();
        $this->requests[$key] = $request;
        return $request;
    }

    protected function asyncRequest(): PooledHttpRequest {
        return new PooledHttpRequest($this->factory->createPendingRequest());
    }

    protected function assertCanRegister(): void {}

    public function getRequests(): dict<arraykey, PooledHttpRequest> {
        return $this->requests;
    }

    public function get(
        string $url,
        dict<string, string> $query = dict[],
    ): void {
        $this->newRequest()->get($url, $query);
    }

    public function head(
        string $url,
        ?dict<string, string> $query = null,
    ): void {
        $this->newRequest()->head($url, $query);
    }

    public function post(string $url, mixed $data = vec[]): void {
        $this->newRequest()->post($url, $data);
    }

    public function put(string $url, mixed $data = vec[]): void {
        $this->newRequest()->put($url, $data);
    }

    public function patch(string $url, mixed $data = vec[]): void {
        $this->newRequest()->patch($url, $data);
    }

    public function delete(string $url, mixed $data = vec[]): void {
        $this->newRequest()->delete($url, $data);
    }

    public function query(string $url, mixed $data = vec[]): void {
        $this->newRequest()->query($url, $data);
    }

    public async function run(?int $concurrency): Awaitable<PoolResults> {
        if ($concurrency is null) {
            $results = await $this->execute(0, null);
            foreach ($results as $result) {
                if ($result is StrayRequestException) throw $result;
            }
            return $results;
        }

        $completed = new Ref<PoolResults>(dict[]);
        await $this->execute($concurrency, ($key, $result) ==> {
            $completed->value[$key] = $result;
        });
        return $completed->value;
    }

    protected async function execute(
        int $concurrency,
        ?PoolObserver $observer,
    ): Awaitable<PoolResults> {
        invariant($concurrency >= 0, 'HTTP concurrency cannot be negative');
        $requests = $this->getRequests();
        if (C\is_empty($requests)) return dict[];
        // Validate and snapshot all entries before starting any of them.
        $work = Dict\map_with_key(
            $requests,
            ($key, $entry) ==> {
                $start = $entry->start();
                return async () ==> {
                    $result = await self::completeRequest($start);
                    if ($observer is nonnull) $observer($key, $result);
                    return $result;
                };
            },
        );
        return await Tasks::run(
            $work,
            $concurrency === 0 ? C\count($requests) : $concurrency,
        );
    }

    private static async function completeRequest(
        (function(): Awaitable<Response>) $start,
    ): Awaitable<PoolResult> {
        try {
            return await $start();
        } catch (\Throwable $failure) {
            return $failure;
        }
    }
}
