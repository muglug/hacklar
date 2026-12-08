namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{
    CurlClient,
    FactoryHttpClient,
    HttpClient,
    MiddlewareHttpClient,
};

case type FakeResponseBody = null | string | vec<mixed> | dict<arraykey, mixed>;
type FakeResponseHeaders = dict<string, RequestHeaderValue>;
type HttpStubHandler = (function(Request): Awaitable<?Response>);
case type HttpStub = int
    | string
    | Response
    | ResponseSequence
    | HttpStubHandler;
case type HttpFakeConfiguration = null
    | dict<string, HttpStub>
    | HttpStubHandler;
type RecordedHttpExchange = (Request, ?Response);
type HttpExchangePredicate = (function(Request, ?Response): bool);
case type ExpectedHttpExchange = string | HttpExchangePredicate;
type HttpClientOptions = shape(
    ?'base_uri' => string,
    ?'headers' => dict<string, string>,
    ?'timeout_ms' => int,
);
// The events the client dispatches, as Laravel's PendingRequest does.
case type HttpClientEvent = Events\RequestSending
    | Events\ResponseReceived
    | Events\ConnectionFailed;
case type GlobalHttpClientOptions = HttpClientOptions
    | (function(): HttpClientOptions);

final class Factory {
    private HttpClient $client;
    private GlobalHttpClientOptions $options = shape();
    private vec<ClientMiddleware> $middleware = vec[];
    private vec<HttpStubHandler> $stubs = vec[];
    private vec<ResponseSequence> $responseSequences = vec[];
    private bool $preventStrayRequests = false;
    private vec<string> $allowedStrayRequestUrls = vec[];
    private bool $recording = false;
    private vec<RecordedHttpExchange> $recorded = vec[];

    // Laravel's constructor takes only the event dispatcher; here the
    // transport comes first.
    public function __construct(
        ?HttpClient $client = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?\Illuminate\Events\Dispatcher<HttpClientEvent> $dispatcher =
            null,
    ) {
        $this->client = $client ?? new CurlClient();
    }

    // The current event dispatcher implementation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDispatcher(
    ): ?\Illuminate\Events\Dispatcher<HttpClientEvent> {
        return $this->dispatcher;
    }

    public function globalOptions(GlobalHttpClientOptions $options): this {
        $this->options = $options;
        return $this;
    }

    public function globalMiddleware(ClientMiddleware $middleware): this {
        $this->middleware[] = $middleware;
        return $this;
    }

    public function globalRequestMiddleware(
        ClientRequestMapper $middleware,
    ): this {
        return $this->globalMiddleware(
            MiddlewareHttpClient::mapRequest($middleware),
        );
    }

    public function globalResponseMiddleware(
        ClientResponseMapper $middleware,
    ): this {
        return $this->globalMiddleware(
            MiddlewareHttpClient::mapResponse($middleware),
        );
    }

    public function getGlobalMiddleware(): vec<ClientMiddleware> {
        return $this->middleware;
    }

    // Run the callback without the global options and middleware.
    public function withoutGlobalConfiguration<T>(
        (function(): T) $callback,
    ): T {
        $middleware = $this->middleware;
        $options = $this->options;
        $this->middleware = vec[];
        $this->options = shape();
        try {
            return $callback();
        } finally {
            $this->middleware = $middleware;
            $this->options = $options;
        }
    }

    // A pending request over this factory's transport, whose stubs and
    // stray-request rules the transport applies, with the global options
    // and middleware.
    public function createPendingRequest(): PendingRequest {
        return $this->newPendingRequest();
    }

    protected function newPendingRequest(): PendingRequest {
        $stubs = $this->stubs;
        $prevent = $this->preventingStrayRequests();
        $allowed = $this->allowedStrayRequestUrls;
        $client = new FactoryHttpClient(
            $this->client,
            (Request $request) ==>
                self::stubResponse($request, $stubs, $prevent, $allowed),
            (Request $request, ?Response $response) ==>
                $this->recordRequestResponsePair($request, $response),
            $this->dispatcher,
        );
        $options = $this->options;
        $options = $options is shape(...) ? $options : $options();
        $request =
            new PendingRequest($client, $options['base_uri'] ?? null, $this);
        foreach ($this->getGlobalMiddleware() as $middleware)
            $request->withMiddleware($middleware);
        $headers = $options['headers'] ?? null;
        if ($headers is nonnull) $request->withHeaders($headers);
        $timeout = $options['timeout_ms'] ?? null;
        if ($timeout is nonnull) $request->totalTimeout($timeout);
        return $request;
    }

    // Laravel's Factory forwards these to a new pending request through
    // __call; here they are explicit.

    public function withOptions(
        PendingRequestOptions $options,
    ): PendingRequest {
        return $this->createPendingRequest()->withOptions($options);
    }

    public function withToken(
        string $token,
        string $type = 'Bearer',
    ): PendingRequest {
        return $this->createPendingRequest()->withToken($token, $type);
    }

    public function withBasicAuth(
        string $username,
        string $password,
    ): PendingRequest {
        return
            $this->createPendingRequest()->withBasicAuth($username, $password);
    }

    public function withDigestAuth(
        string $username,
        string $password,
    ): PendingRequest {
        return
            $this->createPendingRequest()->withDigestAuth($username, $password);
    }

    public function withUserAgent(?string $userAgent): PendingRequest {
        return $this->createPendingRequest()->withUserAgent($userAgent);
    }

    public function withUrlParameters(
        dict<string, string> $parameters = dict[],
    ): PendingRequest {
        return $this->createPendingRequest()->withUrlParameters($parameters);
    }

    public function withQueryParameters(
        dict<string, string> $parameters,
    ): PendingRequest {
        return $this->createPendingRequest()->withQueryParameters($parameters);
    }

    public function withAttributes(
        dict<arraykey, mixed> $attributes,
    ): PendingRequest {
        return $this->createPendingRequest()->withAttributes($attributes);
    }

    public function withBody(
        ?string $content,
        string $contentType = 'application/json',
    ): PendingRequest {
        return $this->createPendingRequest()->withBody($content, $contentType);
    }

    public function accept(string $contentType): PendingRequest {
        return $this->createPendingRequest()->accept($contentType);
    }

    public function acceptJson(): PendingRequest {
        return $this->createPendingRequest()->acceptJson();
    }

    public function asJson(): PendingRequest {
        return $this->createPendingRequest()->asJson();
    }

    public function asForm(): PendingRequest {
        return $this->createPendingRequest()->asForm();
    }

    public function asMultipart(): PendingRequest {
        return $this->createPendingRequest()->asMultipart();
    }

    public function contentType(string $contentType): PendingRequest {
        return $this->createPendingRequest()->contentType($contentType);
    }

    public function timeout(num $seconds): PendingRequest {
        return $this->createPendingRequest()->timeout($seconds);
    }

    public function connectTimeout(num $seconds): PendingRequest {
        return $this->createPendingRequest()->connectTimeout($seconds);
    }

    public function retry(
        RetryTimes $times,
        RetryDelay $sleepMilliseconds = 0,
        ?RetryWhen $when = null,
        bool $throw = true,
    ): PendingRequest {
        return $this->createPendingRequest()
            ->retry($times, $sleepMilliseconds, $when, $throw);
    }

    public function maxRedirects(int $max): PendingRequest {
        return $this->createPendingRequest()->maxRedirects($max);
    }

    public function withoutRedirecting(): PendingRequest {
        return $this->createPendingRequest()->withoutRedirecting();
    }

    public function withoutVerifying(): PendingRequest {
        return $this->createPendingRequest()->withoutVerifying();
    }

    public function sink(ResponseSink $to): PendingRequest {
        return $this->createPendingRequest()->sink($to);
    }

    public function async(bool $async = true): PendingRequest {
        return $this->createPendingRequest()->async($async);
    }

    public function beforeSending(
        (function(Request, PendingRequest): ?Request) $callback,
    ): PendingRequest {
        return $this->createPendingRequest()->beforeSending($callback);
    }

    public function throwIf(
        ResponseCondition $condition,
        ?(function(Response, RequestException): void) $callback = null,
    ): PendingRequest {
        return $this->createPendingRequest()->throwIf($condition, $callback);
    }

    public function throw(
        ?(function(Response, RequestException): void) $callback = null,
    ): PendingRequest {
        return $this->createPendingRequest()->throw($callback);
    }

    public function baseUrl(string $url): PendingRequest {
        return $this->createPendingRequest()->baseUrl($url);
    }

    public function withHeaders(dict<string, string> $headers): PendingRequest {
        return $this->createPendingRequest()->withHeaders($headers);
    }

    public function withMiddleware(
        ClientMiddleware $middleware,
    ): PendingRequest {
        return $this->createPendingRequest()->withMiddleware($middleware);
    }

    public function withRequestMiddleware(
        ClientRequestMapper $middleware,
    ): PendingRequest {
        return
            $this->createPendingRequest()->withRequestMiddleware($middleware);
    }

    public function withResponseMiddleware(
        ClientResponseMapper $middleware,
    ): PendingRequest {
        return
            $this->createPendingRequest()->withResponseMiddleware($middleware);
    }

    public async function pool(
        (function(Pool): void) $configure,
        ?int $concurrency = 0,
    ): Awaitable<PoolResults> {
        $pool = new Pool($this);
        $configure($pool);
        return await $pool->run($concurrency);
    }

    public function batch((function(Batch): void) $configure): Batch {
        $batch = new Batch($this);
        $configure($batch);
        return $batch;
    }

    public function get(
        string $url,
        dict<string, string> $query = dict[],
    ): Awaitable<Response> {
        return $this->createPendingRequest()->get($url, $query);
    }

    public function head(
        string $url,
        ?dict<string, string> $query = null,
    ): Awaitable<Response> {
        return $this->createPendingRequest()->head($url, $query);
    }

    public function post(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        return $this->createPendingRequest()->post($url, $data);
    }

    public function put(string $url, mixed $data = vec[]): Awaitable<Response> {
        return $this->createPendingRequest()->put($url, $data);
    }

    public function patch(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        return $this->createPendingRequest()->patch($url, $data);
    }

    public function delete(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        return $this->createPendingRequest()->delete($url, $data);
    }

    public function query(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        return $this->createPendingRequest()->query($url, $data);
    }

    public function send(
        string $method,
        string $url,
        ?string $body = null,
    ): Awaitable<Response> {
        return $this->createPendingRequest()->send($method, $url, $body);
    }

    public static function response(
        FakeResponseBody $body = null,
        int $status = 200,
        FakeResponseHeaders $headers = dict[],
    ): Response {
        invariant(
            $status >= 100 && $status < 600,
            'HTTP status code must be between 100 and 599.',
        );
        $normalized = self::normalizeResponseHeaders($headers);
        if ($body is dict<_, _> || $body is vec<_>) {
            $encoded = \json_encode($body);
            if (!($encoded is string))
                throw new \InvalidArgumentException(
                    'HTTP fake response body could not be JSON encoded.',
                );
            $body = $encoded;
            $normalized['content-type'] = vec['application/json'];
        }
        return new Response(shape(
            'status' => $status,
            'body' => $body ?? '',
            'headers' => $normalized,
        ));
    }

    // Lowercased header names with their values as lists.
    protected static function normalizeResponseHeaders(
        FakeResponseHeaders $headers,
    ): dict<string, vec<string>> {
        $normalized = dict[];
        foreach ($headers as $name => $values)
            $normalized[Str\lowercase($name)] =
                $values is string ? vec[$values] : $values;
        return $normalized;
    }

    // A RequestException over a fake response, for use in stubs.
    public static function failedRequest(
        FakeResponseBody $body = null,
        int $status = 200,
        FakeResponseHeaders $headers = dict[],
    ): RequestException {
        return new RequestException(self::response($body, $status, $headers));
    }

    public static function failedConnection(
        ?string $message = null,
    ): HttpStubHandler {
        return async (Request $_request) ==> {
            throw new ConnectionException(
                $message ?? 'HTTP fake connection failed.',
            );
        };
    }

    public function sequence(
        vec<ResponseSequenceEntry> $responses = vec[],
    ): ResponseSequence {
        $sequence = new ResponseSequence($responses);
        $this->responseSequences[] = $sequence;
        return $sequence;
    }

    public function fakeSequence(string $url = '*'): ResponseSequence {
        $sequence = $this->sequence();
        $this->stubUrl($url, $sequence);
        return $sequence;
    }

    public function fake(HttpFakeConfiguration $callback = null): this {
        $this->recording = true;
        $this->recorded = vec[];
        if ($callback is dict<_, _>) {
            foreach ($callback as $url => $stub)
                $this->stubUrl($url, $stub);
        } else {
            $this->stubs[] =
                $callback ?? (async (Request $_request) ==> self::response());
        }
        return $this;
    }

    public function stubUrl(string $url, HttpStub $callback): this {
        $pattern = Str\starts_with($url, '*') ? $url : '*'.$url;
        return $this->fake(async (Request $request) ==> {
            if (!self::matches($pattern, $request->url())) return null;
            if ($callback is int) return self::response(null, $callback);
            if ($callback is string) return self::response($callback);
            if ($callback is Response) return $callback;
            if ($callback is ResponseSequence)
                return await $callback->nextResponse($request);
            return await $callback($request);
        });
    }

    private static async function stubResponse(
        Request $request,
        vec<HttpStubHandler> $stubs,
        bool $prevent,
        vec<string> $allowed,
    ): Awaitable<?Response> {
        foreach ($stubs as $stub) {
            $response = await $stub($request);
            if ($response is nonnull) return $response;
        }
        $url = $request->url();
        if (
            $prevent &&
            !C\any($allowed, $pattern ==> self::matches($pattern, $url))
        )
            throw new StrayRequestException($url);
        return null;
    }

    private static function matches(string $pattern, string $uri): bool {
        $regex = Str\replace(\preg_quote($pattern, '~') as string, '\\*', '.*');
        return \preg_match('~^'.$regex.'$~sD', $uri) === 1;
    }

    public function preventStrayRequests(bool $prevent = true): this {
        $this->preventStrayRequests = $prevent;
        return $this;
    }

    public function preventingStrayRequests(): bool {
        return $this->preventStrayRequests;
    }

    public function allowStrayRequests(?vec<string> $only = null): this {
        $this->allowedStrayRequestUrls = $only ?? vec[];
        if ($only is null) $this->preventStrayRequests(false);
        return $this;
    }

    // Whether a request to the URL may reach the transport.
    public function isAllowedRequestUrl(string $url): bool {
        return !$this->preventStrayRequests ||
            C\any(
                $this->allowedStrayRequestUrls,
                $pattern ==> self::matches($pattern, $url),
            );
    }

    public function record(): this {
        $this->recording = true;
        return $this;
    }

    public function recordRequestResponsePair(
        Request $request,
        ?Response $response,
    ): void {
        if ($this->recording) $this->recorded[] = tuple($request, $response);
    }

    public function recorded(
        ?HttpExchangePredicate $callback = null,
    ): vec<RecordedHttpExchange> {
        return $callback is null
            ? $this->recorded
            : Vec\filter(
                $this->recorded,
                $pair ==> $callback($pair[0], $pair[1]),
            );
    }

    public function assertSent(HttpExchangePredicate $callback): void {
        invariant(
            !C\is_empty($this->recorded($callback)),
            'An expected request was not recorded.',
        );
    }

    public function assertSentInOrder(
        vec<ExpectedHttpExchange> $callbacks,
    ): void {
        $this->assertSentCount(C\count($callbacks));
        foreach ($callbacks as $index => $callback) {
            list($request, $response) = $this->recorded[$index];
            $matches = $callback is string
                ? $request->url() === $callback
                : $callback($request, $response);
            invariant(
                $matches,
                'An expected request (#%d) was not recorded.',
                $index + 1,
            );
        }
    }

    public function assertNotSent(HttpExchangePredicate $callback): void {
        invariant(
            C\is_empty($this->recorded($callback)),
            'Unexpected request was recorded.',
        );
    }

    public function assertNothingSent(): void {
        $this->assertSentCount(0);
    }

    public function assertSentCount(int $count): void {
        invariant(
            C\count($this->recorded) === $count,
            'Expected %d recorded requests; found %d.',
            $count,
            C\count($this->recorded),
        );
    }

    public function assertSequencesAreEmpty(): void {
        invariant(
            C\every(
                $this->responseSequences,
                $sequence ==> $sequence->isEmpty(),
            ),
            'Not all response sequences are empty.',
        );
    }
}
