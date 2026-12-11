namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, IO, Math, OS, Regex, Str, Vec};
use type Illuminate\Contracts\Support\Arrayable;
use type Hacklar\{HttpClientCookieJar, HttpDeadline, MiddlewareHttpClient};

case type RetryTimes = int | vec<int>;
case type RetryDelay = int | (function(int, \Exception): int);
type RetryWhen = (function(?\Exception, PendingRequest, string): bool);
type ClientRequestHandler = (function(Request): Awaitable<Response>);
type ClientMiddleware = (function(
    Request,
    ClientRequestHandler,
): Awaitable<Response>);
type ClientRequestMapper = (function(Request): Request);
type ClientResponseMapper = (function(Response): Response);
case type MultipartContents = null
    | bool
    | int
    | float
    | string
    | IO\ReadHandle;
type MultipartPart = shape(
    'name' => string,
    'contents' => MultipartContents,
    ?'filename' => string,
    ?'type' => string,
    ?'headers' => dict<string, string>,
);
case type MultipartAttachment = string | vec<MultipartPart>;
// Guzzle's allow_redirects option: on or off, or redirect settings.
type RedirectOptions = shape(
    ?'max' => int,
    ?'strict' => bool,
    ?'protocols' => vec<string>,
);
case type AllowRedirects = bool | RedirectOptions;
// Guzzle's sink option: a file path or a handle the body is written to.
case type ResponseSink = string | IO\WriteHandle;
// The Guzzle request options this client supports, as Laravel's
// withOptions() takes them: headers and query are merged, the rest
// replace. 'timeout' and 'connect_timeout' are seconds; 'auth' is a user,
// password and optional scheme ('basic', 'digest' or 'ntlm').
type PendingRequestOptions = shape(
    ?'allow_redirects' => AllowRedirects,
    ?'verify' => bool,
    ?'timeout' => num,
    ?'connect_timeout' => num,
    ?'sink' => ResponseSink,
    ?'headers' => dict<string, string>,
    ?'query' => dict<string, string>,
    ?'auth' => vec<string>,
);
type PreparedRequestBody = shape(
    'contents' => ?string,
    ?'content_type' => string,
    ?'boundary' => string,
);

// Laravel's PendingRequest over a Hacklar\HttpClient transport rather than
// Guzzle. Requests return Awaitables. Redirects, stubs, request
// attributes and the configured middleware run as typed ClientMiddleware
// around the transport, in Guzzle's handler-stack order; TLS verification,
// connect timeouts and digest/NTLM credentials reach transports that take
// HttpTransportOptions; buildHandlerStack() and buildStubHandler() build
// that stack. Not ported: the Guzzle and PSR-7 plumbing (buildClient,
// pushHandlers, the other *Handler builders, createClient,
// getReusableClient, makePromise, the marshal/normalize/parse helpers,
// populateResponse, multipart stream wrapping), the event dispatch
// helpers (FactoryHttpClient dispatches the events), and macros.
final class PendingRequest {
    use \Illuminate\Support\Traits\Conditionable;

    private bool $successOnly = false;
    private ?(function(Response, RequestException): void) $throwCallback = null;
    private ?(function(Response): bool) $throwIfCallback = null;
    private dict<string, string> $queryParameters = dict[];
    // The query of the request being sent, from get() or head().
    private dict<string, string> $requestQuery = dict[];
    private dict<string, string> $urlParameters = dict[];
    private int $attempts = 1;
    private vec<int> $backoff = vec[];
    private RetryDelay $retryDelay = 0;
    private bool $retryThrow = true;
    private ?int $totalTimeoutMs = null;
    private ?int $attemptTimeoutMs = null;
    private ?RetryWhen $retryCondition = null;
    private ?ExceptionTruncation $truncateExceptionsAt = null;
    private dict<string, string> $defaults = dict[];
    private string $bodyFormat = 'json';
    private ?string $pendingBody = null;
    private vec<MultipartPart> $pendingFiles = vec[];
    private ?HttpClientCookieJar $cookieJar = null;
    private vec<ClientMiddleware> $middleware = vec[];
    private AllowRedirects $allowRedirects = true;
    private ?bool $verify = null;
    private ?num $connectTimeout = null;
    private ?ResponseSink $sink = null;
    private ?(string, string, string) $transportAuth = null;
    private dict<arraykey, mixed> $attributes = dict[];
    private vec<HttpStubHandler> $stubCallbacks = vec[];
    private bool $preventStrayRequests = false;
    private vec<string> $allowedStrayRequestUrls = vec[];
    private ?ClientRequestHandler $handler = null;
    private bool $async = false;
    private ?Awaitable<Response> $promise = null;
    public function __construct(
        private \Hacklar\HttpClient $client,
        private ?string $base = null,
        private ?Factory $factory = null,
    ) {
        if ($base is nonnull) self::validateBaseUrl($base);
    }

    public function baseUrl(string $url): this {
        self::validateBaseUrl($url);
        $this->base = $url;
        return $this;
    }

    private static function validateBaseUrl(string $base): void {
        invariant(
            self::isHttpUrl($base) && !Str\contains($base, '?'),
            'Invalid base URL',
        );
    }
    public function withHeaders(dict<string, string> $headers): this {
        foreach ($headers as $name => $value)
            $this->defaults[Str\lowercase($name)] = $value;
        return $this;
    }

    public function withHeader(string $name, string $value): this {
        return $this->withHeaders(dict[$name => $value]);
    }

    // Header names are case-insensitive, so replacing is setting.
    public function replaceHeaders(dict<string, string> $headers): this {
        return $this->withHeaders($headers);
    }

    public function withBasicAuth(string $username, string $password): this {
        invariant(!Str\contains($username, ':'), 'Invalid basic auth username');
        return $this->withHeaders(dict[
            'Authorization' => 'Basic '.\base64_encode($username.':'.$password),
        ]);
    }

    // A null user agent drops the header.
    public function withUserAgent(?string $userAgent): this {
        if ($userAgent is null) {
            unset($this->defaults['user-agent']);
            return $this;
        }
        return $this->withHeaders(dict['User-Agent' => Str\trim($userAgent)]);
    }

    // Query parameters added to every request this client sends.
    public function withQueryParameters(
        dict<string, string> $parameters,
    ): this {
        foreach ($parameters as $name => $value)
            $this->queryParameters[$name] = $value;
        return $this;
    }

    // Values for {name} (encoded) and {+name} (reserved characters kept)
    // placeholders in request URLs.
    public function withUrlParameters(
        dict<string, string> $parameters = dict[],
    ): this {
        foreach ($parameters as $name => $value)
            $this->urlParameters[$name] = $value;
        return $this;
    }

    protected function expandUrlParameters(string $url): string {
        if (C\is_empty($this->urlParameters) || !Str\contains($url, '{'))
            return $url;
        return Regex\replace_with(
            $url,
            re'/\{([^}]*)\}/',
            $match ==> {
                $expression = $match[1];
                $reserved = Str\starts_with($expression, '+');
                $name = $reserved ? Str\slice($expression, 1) : $expression;
                invariant(
                    Regex\matches($name, re'/^[A-Za-z0-9_.]+$/D'),
                    'Unsupported URL template expression',
                );
                $value = $this->urlParameters[$name] ?? '';
                return $reserved
                    ? Regex\replace_with(
                        $value,
                        re'/[^A-Za-z0-9\-._~:\/?#\[\]@!$&\'()*+,;=%]/',
                        $char ==> \rawurlencode($char[0]),
                    )
                    : \rawurlencode($value);
            },
        );
    }

    // Throws RequestException for client and server errors, after calling
    // the callback with the response and exception.
    public function throw(
        ?(function(Response, RequestException): void) $callback = null,
    ): this {
        $this->throwCallback = $callback;
        return $this->ensureSuccessful();
    }

    // With a callback condition, a failed response throws only when the
    // callback returns true for it.
    public function throwIf(
        ResponseCondition $condition,
        ?(function(Response, RequestException): void) $callback = null,
    ): this {
        if ($condition is bool) {
            return $condition ? $this->throw($callback) : $this;
        }
        $this->throwIfCallback = $condition;
        return $this->throw($callback);
    }

    public function throwUnless(ResponseCondition $condition): this {
        return $this->throwIf(
            $condition is bool
                ? !$condition
                : (Response $response) ==> !$condition($response),
        );
    }

    private function shouldThrow(Response $response): bool {
        $condition = $this->throwIfCallback;
        return $this->successOnly &&
            !$response->successful() &&
            ($condition is null || $condition($response));
    }

    private function failure(Response $response): RequestException {
        $exception =
            new RequestException($response, $this->truncateExceptionsAt);
        $callback = $this->throwCallback;
        if ($callback is nonnull) $callback($response, $exception);
        return $exception;
    }

    // Runs before each request is sent; a returned request replaces it.
    public function beforeSending(
        (function(Request, PendingRequest): ?Request) $callback,
    ): this {
        return $this->withRequestMiddleware(
            $request ==> $callback($request, $this) ?? $request,
        );
    }

    // Runs on each response; a returned response replaces it.
    public function afterResponse(
        (function(Response): ?Response) $callback,
    ): this {
        return $this->withResponseMiddleware(
            $response ==> $callback($response) ?? $response,
        );
    }

    public function withMiddleware(ClientMiddleware $middleware): this {
        $this->middleware[] = $middleware;
        return $this;
    }

    public function withRequestMiddleware(
        ClientRequestMapper $middleware,
    ): this {
        return $this->withMiddleware(
            MiddlewareHttpClient::mapRequest($middleware),
        );
    }

    public function withResponseMiddleware(
        ClientResponseMapper $middleware,
    ): this {
        return $this->withMiddleware(
            MiddlewareHttpClient::mapResponse($middleware),
        );
    }
    public function withToken(string $token, string $type = 'Bearer'): this {
        return $this->withHeaders(
            dict['Authorization' => Str\trim($type.' '.$token)],
        );
    }

    // Digest and NTLM credentials are negotiated by the transport, as
    // Guzzle's curl handler does; fakes ignore them.
    public function withDigestAuth(string $username, string $password): this {
        $this->transportAuth = tuple($username, $password, 'digest');
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withNtlmAuth(string $username, string $password): this {
        $this->transportAuth = tuple($username, $password, 'ntlm');
        return $this;
    }

    // Attributes given to each request before it is sent; nested values
    // merge as array_merge_recursive does.
    public function withAttributes(dict<arraykey, mixed> $attributes): this {
        $this->attributes =
            self::mergeRecursive($this->attributes, $attributes);
        return $this;
    }

    private static function mergeRecursive(
        dict<arraykey, mixed> $into,
        dict<arraykey, mixed> $from,
    ): dict<arraykey, mixed> {
        foreach ($from as $key => $value) {
            if ($key is int) {
                $next = 0;
                foreach ($into as $index => $_) {
                    if ($index is int && $index >= $next) $next = $index + 1;
                }
                $into[$next] = $value;
                continue;
            }
            if (!C\contains_key($into, $key)) {
                $into[$key] = $value;
                continue;
            }
            $current = $into[$key];
            $left = $current is dict<_, _>
                ? dict($current)
                : ($current is vec<_> ? dict($current) : dict[0 => $current]);
            $right = $value is dict<_, _>
                ? dict($value)
                : ($value is vec<_> ? dict($value) : dict[0 => $value]);
            $into[$key] = self::mergeRecursive($left, $right);
        }
        return $into;
    }

    // Laravel's withOptions(): the given Guzzle options over the current
    // ones, merging headers and query parameters.
    public function withOptions(PendingRequestOptions $options): this {
        $redirects = $options['allow_redirects'] ?? null;
        if ($redirects is nonnull) $this->allowRedirects = $redirects;
        $verify = $options['verify'] ?? null;
        if ($verify is nonnull) $this->verify = $verify;
        $timeout = $options['timeout'] ?? null;
        if ($timeout is nonnull) $this->timeout($timeout);
        $connect = $options['connect_timeout'] ?? null;
        if ($connect is nonnull) $this->connectTimeout($connect);
        $sink = $options['sink'] ?? null;
        if ($sink is nonnull) $this->sink($sink);
        $headers = $options['headers'] ?? null;
        if ($headers is nonnull) $this->withHeaders($headers);
        $query = $options['query'] ?? null;
        if ($query is nonnull) $this->withQueryParameters($query);
        $auth = $options['auth'] ?? null;
        if ($auth is nonnull) {
            $user = $auth[0] ?? '';
            $password = $auth[1] ?? '';
            $scheme = Str\lowercase($auth[2] ?? 'basic');
            if ($scheme === 'digest') $this->withDigestAuth($user, $password);
            else if ($scheme === 'ntlm') $this->withNtlmAuth($user, $password);
            else $this->withBasicAuth($user, $password);
        }
        return $this;
    }

    // The options as Guzzle would see them.
    public function getOptions(): PendingRequestOptions {
        $options = shape(
            'allow_redirects' => $this->allowRedirects,
            'headers' => $this->defaults,
        );
        if (!C\is_empty($this->queryParameters))
            $options['query'] = $this->queryParameters;
        $verify = $this->verify;
        if ($verify is nonnull) $options['verify'] = $verify;
        $timeout = $this->attemptTimeoutMs;
        if ($timeout is nonnull) $options['timeout'] = $timeout / 1000;
        $connect = $this->connectTimeout;
        if ($connect is nonnull) $options['connect_timeout'] = $connect;
        $sink = $this->sink;
        if ($sink is nonnull) $options['sink'] = $sink;
        $auth = $this->transportAuth;
        if ($auth is nonnull)
            $options['auth'] = vec[$auth[0], $auth[1], $auth[2]];
        return $options;
    }

    // Laravel's mergeOptions(): the current options with the given ones
    // over them, without changing this request.
    public function mergeOptions(
        PendingRequestOptions ...$options
    ): PendingRequestOptions {
        $copy = clone $this;
        foreach ($options as $option)
            $copy->withOptions($option);
        return $copy->getOptions();
    }

    public function maxRedirects(int $max): this {
        $current = $this->allowRedirects;
        $settings = $current is bool ? shape() : $current;
        $settings['max'] = $max;
        $this->allowRedirects = $settings;
        return $this;
    }

    public function withoutRedirecting(): this {
        $this->allowRedirects = false;
        return $this;
    }

    public function withoutVerifying(): this {
        $this->verify = false;
        return $this;
    }

    // Write each response body to a file path or handle as well.
    public function sink(ResponseSink $to): this {
        $this->sink = $to;
        return $this;
    }

    // The connection deadline, in seconds.
    public function connectTimeout(num $seconds): this {
        invariant($seconds >= 0, 'HTTP connect timeout must be non-negative');
        $this->connectTimeout = $seconds;
        return $this;
    }

    // Requests here always return an Awaitable; async() records the flag,
    // and getPromise() is the Awaitable of the last request sent while it
    // was set, as Laravel's async() returns the Guzzle promise.
    public function async(bool $async = true): this {
        $this->async = $async;
        return $this;
    }

    public function getPromise(): ?Awaitable<Response> {
        return $this->promise;
    }

    // Stub handlers tried before the transport, as the factory's fake()
    // registers them; the first response wins.
    public function stub(vec<HttpStubHandler> $callback): this {
        $this->stubCallbacks = $callback;
        return $this;
    }

    // Throw StrayRequestException for requests no stub answers.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function preventStrayRequests(bool $prevent = true): this {
        $this->preventStrayRequests = $prevent;
        return $this;
    }

    // URL patterns that may still reach the transport.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function allowStrayRequests(vec<string> $only): this {
        $this->allowedStrayRequestUrls = $only;
        return $this;
    }

    public function isAllowedRequestUrl(string $url): bool {
        if (!$this->preventStrayRequests) return true;
        return C\any(
            $this->allowedStrayRequestUrls,
            $pattern ==> \Illuminate\Support\Str::is($pattern, $url),
        );
    }

    // Replace the transport.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setClient(\Hacklar\HttpClient $client): this {
        $this->client = $client;
        return $this;
    }

    // Laravel's setHandler() replaces Guzzle's handler; here the handler
    // answers each request in place of the transport.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setHandler(ClientRequestHandler $handler): this {
        $this->handler = $handler;
        return $this;
    }

    // Dump each request, after the given values, before it is sent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dump(mixed ...$values): this {
        return $this->beforeSending(($request, $_pending) ==> {
            foreach ($values as $value)
                \var_dump($value);
            \var_dump($request);
            return null;
        });
    }

    // Dump each request before it is sent and end the script.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dd(mixed ...$values): this {
        return $this->beforeSending(($request, $_pending) ==> {
            foreach ($values as $value)
                \var_dump($value);
            \var_dump($request);
            exit(1);
        });
    }

    public function withCookies(
        dict<string, string> $cookies,
        string $domain,
    ): this {
        $this->cookieJar = HttpClientCookieJar::fromArray($cookies, $domain);
        return $this;
    }

    public function withBody(
        ?string $content,
        string $contentType = 'application/json',
    ): this {
        $this->pendingBody = $content;
        return $this->bodyFormat('body')->contentType($contentType);
    }

    public function asJson(): this {
        return $this->bodyFormat('json')->contentType('application/json');
    }

    public function asForm(): this {
        return $this->bodyFormat('form_params')
            ->contentType('application/x-www-form-urlencoded');
    }

    public function attach(
        MultipartAttachment $name,
        MultipartContents $contents = '',
        ?string $filename = null,
        dict<string, string> $headers = dict[],
    ): this {
        if ($name is vec<_>) {
            $this->pendingFiles = Vec\concat($this->pendingFiles, $name);
        } else {
            $part = shape('name' => $name, 'contents' => $contents);
            if ($filename is nonnull) $part['filename'] = $filename;
            if (!C\is_empty($headers)) $part['headers'] = $headers;
            $this->pendingFiles[] = $part;
        }
        return $this->asMultipart();
    }

    public function asMultipart(): this {
        return $this->bodyFormat('multipart');
    }

    public function bodyFormat(string $format): this {
        if (
            !C\contains(
                keyset['body', 'json', 'form_params', 'multipart'],
                $format,
            )
        ) {
            throw new \InvalidArgumentException('Unsupported HTTP body format');
        }
        $this->bodyFormat = $format;
        return $this;
    }

    public function contentType(string $contentType): this {
        return $this->withHeaders(dict['Content-Type' => $contentType]);
    }

    public function acceptJson(): this {
        return $this->accept('application/json');
    }

    public function accept(string $contentType): this {
        return $this->withHeaders(dict['Accept' => $contentType]);
    }
    public function retry(
        RetryTimes $times,
        RetryDelay $sleepMilliseconds = 0,
        ?RetryWhen $when = null,
        bool $throw = true,
    ): this {
        $this->attempts = $times is vec<_> ? C\count($times) + 1 : $times;
        $this->backoff = $times is vec<_> ? $times : vec[];
        $this->retryDelay = $sleepMilliseconds;
        $this->retryCondition = $when;
        $this->retryThrow = $throw;
        return $this;
    }
    // The deadline for each attempt, in seconds. totalTimeout bounds every
    // attempt and retry delay together; both apply when set.
    public function timeout(num $seconds): this {
        invariant($seconds >= 0, 'HTTP timeout must be non-negative');
        $milliseconds = (int)Math\ceil($seconds * 1000);
        $this->attemptTimeoutMs = $milliseconds === 0 ? null : $milliseconds;
        return $this;
    }

    public function totalTimeout(int $milliseconds): this {
        invariant(
            $milliseconds >= 0,
            'HTTP total timeout must be non-negative',
        );
        $this->totalTimeoutMs = $milliseconds === 0 ? null : $milliseconds;
        return $this;
    }
    private static function encode(dict<string, string> $values): string {
        $items = vec[];
        foreach ($values as $key => $value)
            $items[] = \rawurlencode($key).'='.\rawurlencode($value);
        return Str\join($items, '&');
    }
    public function ensureSuccessful(): this {
        $this->successOnly = true;
        return $this;
    }

    private static function isHttpUrl(string $url): bool {
        if (Regex\matches($url, re'/[\x00-\x20\x7f\\\\#]/')) return false;
        $parsed = \parse_url($url);
        $parts = $parsed is dict<_, _> ? $parsed : dict[];
        $scheme = $parts['scheme'] ?? null;
        $host = $parts['host'] ?? null;
        return ($scheme === 'http' || $scheme === 'https') &&
            $host is string &&
            $host !== '' &&
            !C\contains_key($parts, 'user') &&
            !C\contains_key($parts, 'pass');
    }

    // Laravel's buildUrl() plus Guzzle's query option: the client's query
    // parameters merged with the request's replace the URL's query string,
    // and a relative path is joined to the base URL.
    private function url(string $path): string {
        $query = $this->queryParameters;
        foreach ($this->requestQuery as $name => $value)
            $query[$name] = $value;
        $this->requestQuery = dict[];
        $path = $this->expandUrlParameters($path);
        if (!C\is_empty($query))
            $path = Str\split($path, '?', 2)[0].'?'.self::encode($query);
        $base = $this->base;
        if (
            $base is nonnull &&
            !Str\starts_with($path, 'http://') &&
            !Str\starts_with($path, 'https://')
        )
            $path = Str\trim_right($base, '/').'/'.Str\trim_left($path, '/');
        invariant(self::isHttpUrl($path), 'Expected an absolute HTTP URL');
        return $path;
    }

    public async function open(
        string $method,
        string $path,
        ?string $body = null,
    ): Awaitable<\Hacklar\StreamResponse> {
        $url = $this->url($path);
        $deadline = $this->createDeadline();
        $prepared = await $this->prepareBody($body, null, $deadline);
        list($reply, $response) = await $this->attempt(
            $method,
            $url,
            $deadline,
            $client ==> \Hacklar\HttpStreams::open(
                $client,
                $method,
                $url,
                $this->headersFor($prepared, $url),
                $prepared['contents'],
            ),
            ($response, $sentUrl) ==>
                $this->describeStream($response, $sentUrl),
            (\Hacklar\StreamResponse $response) ==> $response['body']->close(),
        );
        if ($this->shouldThrow($response)) {
            $reply['body']->close();
            throw $this->failure($response);
        }
        return $reply;
    }

    private function describeStream(
        \Hacklar\StreamResponse $response,
        string $url,
    ): Response {
        return $this->newResponse(
            shape(
                'status' => $response['status'],
                'headers' => $response['headers'],
                'body' => '',
            ),
            $url,
        );
    }

    public function send(
        string $method,
        string $url,
        ?string $body = null,
    ): Awaitable<Response> {
        return $this->sendRequest($method, $url, $body, null);
    }

    public function pool(
        (function(Pool): void) $callback,
        ?int $concurrency = 0,
    ): Awaitable<PoolResults> {
        return $this->groupFactory()->pool($callback, $concurrency);
    }

    public function batch((function(Batch): void) $callback): Batch {
        return $this->groupFactory()->batch($callback);
    }

    private function groupFactory(): Factory {
        $factory = $this->factory;
        if ($factory is nonnull) return $factory;
        $factory = new Factory($this->client);
        $base = $this->base;
        if ($base is nonnull)
            $factory->globalOptions(shape('base_uri' => $base));
        return $factory;
    }

    // Laravel's sendRequest(): the request, recorded as the promise when
    // async() is set.
    protected function sendRequest(
        string $method,
        string $url,
        ?string $body,
        mixed $data,
        ?vec<MultipartPart> $parts = null,
    ): Awaitable<Response> {
        $promise = $this->transferRequest($method, $url, $body, $data, $parts);
        if ($this->async) $this->promise = $promise;
        return $promise;
    }

    private async function transferRequest(
        string $method,
        string $path,
        ?string $body,
        mixed $data,
        ?vec<MultipartPart> $parts,
    ): Awaitable<Response> {
        $url = $this->url($path);
        $deadline = $this->createDeadline();
        $prepared = await $this->prepareBody($body, $data, $deadline, $parts);
        list($_transport, $reply) = await $this->attempt(
            $method,
            $url,
            $deadline,
            $client ==> $client->request(
                $method,
                $url,
                $this->headersFor($prepared, $url),
                $prepared['contents'],
            ),
            ($response, $sentUrl) ==> $this->newResponse($response, $sentUrl),
        );
        await $this->writeSink($reply);
        if ($this->shouldThrow($reply)) throw $this->failure($reply);
        return $reply;
    }

    private async function writeSink(Response $response): Awaitable<void> {
        $sink = $this->sink;
        if ($sink is null) return;
        if ($sink is string) {
            $file = \HH\Lib\File\open_write_only(
                $sink,
                \HH\Lib\File\WriteMode::TRUNCATE,
            );
            using ($file->closeWhenDisposed()) {
                await $file->writeAllAsync($response->body());
            }
            return;
        }
        await $sink->writeAllAsync($response->body());
    }

    private function headersFor(
        PreparedRequestBody $body,
        string $url,
    ): dict<string, string> {
        $headers = $this->defaults;
        $boundary = $body['boundary'] ?? null;
        $contentType = $body['content_type'] ?? null;
        if ($boundary is nonnull) {
            $headers['content-type'] =
                'multipart/form-data; boundary='.$boundary;
        } else if ($contentType is nonnull) {
            $headers['content-type'] ??= $contentType;
        }
        $cookie = $this->cookieJar?->headerFor($url);
        if ($cookie is nonnull) $headers['cookie'] = $cookie;
        return $headers;
    }

    private async function prepareBody(
        ?string $body,
        mixed $data,
        ?HttpDeadline $deadline,
        ?vec<MultipartPart> $parts = null,
    ): Awaitable<PreparedRequestBody> {
        $pending = $this->pendingBody;
        $files = $this->pendingFiles;
        $this->pendingBody = null;
        $this->pendingFiles = vec[];
        if ($body is nonnull) return shape('contents' => $body);
        if ($parts is nonnull)
            return await self::encodeMultipart($parts, $deadline);
        if (
            $this->bodyFormat === 'multipart' &&
            ($data is nonnull || !C\is_empty($files))
        ) {
            return await self::encodeMultipart(
                Vec\concat($this->parseMultipartBodyFormat($data), $files),
                $deadline,
            );
        }
        if ($this->bodyFormat === 'body' || $data is null)
            return shape('contents' => $pending);
        if ($this->bodyFormat === 'form_params') {
            $values = $data is Arrayable<_, _> ? $data->toArray() : $data;
            if (!($values is dict<_, _> || $values is vec<_>)) {
                throw new \InvalidArgumentException(
                    'HTTP form data must be a dictionary or vector',
                );
            }
            return shape(
                'contents' =>
                    \http_build_query($values, '', '&', \PHP_QUERY_RFC1738),
                'content_type' => 'application/x-www-form-urlencoded',
            );
        }
        $values = !($data is \JsonSerializable) && $data is Arrayable<_, _>
            ? $data->toArray()
            : $data;
        return shape(
            'contents' => self::encodeJson($values),
            'content_type' => 'application/json',
        );
    }

    protected function parseMultipartBodyFormat(
        mixed $data,
    ): vec<MultipartPart> {
        if ($data is null) return vec[];
        $values = $data is Arrayable<_, _> ? $data->toArray() : $data;
        if (!($values is dict<_, _> || $values is vec<_>))
            throw new \InvalidArgumentException(
                'HTTP multipart data must be a dictionary or vector',
            );

        $parts = vec[];
        foreach ($values as $key => $value) {
            if (
                !($value is dict<_, _>) ||
                !C\contains_key($value, 'name') ||
                !C\contains_key($value, 'contents')
            ) {
                $parts[] = shape(
                    'name' => (string)$key,
                    'contents' => self::multipartContents($value),
                );
                continue;
            }
            $part = shape(
                'name' => $value['name'] as string,
                'contents' => self::multipartContents($value['contents']),
            );
            $filename = $value['filename'] ?? null;
            if ($filename is nonnull) $part['filename'] = $filename as string;
            $type = $value['type'] ?? null;
            if ($type is nonnull) $part['type'] = $type as string;
            $explicitHeaders = $value['headers'] ?? null;
            if ($explicitHeaders is nonnull) {
                $headers = dict[];
                $explicitHeaders = $explicitHeaders as dict<_, _>;
                foreach ($explicitHeaders as $name => $header)
                    $headers[$name as string] = $header as string;
                $part['headers'] = $headers;
            }
            $parts[] = $part;
        }
        return $parts;
    }

    private static function multipartContents(mixed $value): MultipartContents {
        if (
            $value is null ||
            $value is bool ||
            $value is int ||
            $value is float ||
            $value is string ||
            $value is IO\ReadHandle
        ) return $value;
        throw new \InvalidArgumentException('Invalid multipart contents');
    }

    private static function encodeJson(mixed $value): string {
        $encoded = \json_encode($value);
        invariant($encoded is string, 'Invalid JSON request body');
        return $encoded;
    }

    protected function newResponse(
        \Hacklar\ClientResponse $response,
        string $url,
    ): Response {
        $result = new Response($response, $url, $this->cookieJar);
        $length = $this->truncateExceptionsAt;
        if ($length is int) return $result->truncateExceptionsAt($length);
        if ($length === false) return $result->dontTruncateExceptions();
        return $result;
    }

    public function truncateExceptionsAt(int $length): this {
        $this->truncateExceptionsAt = $length;
        return $this;
    }

    public function dontTruncateExceptions(): this {
        $this->truncateExceptionsAt = false;
        return $this;
    }

    private function createDeadline(): ?HttpDeadline {
        $timeout = $this->totalTimeoutMs;
        return $timeout is null ? null : new HttpDeadline($timeout);
    }

    private async function attempt<T>(
        string $method,
        string $url,
        ?HttpDeadline $deadline,
        (function(\Hacklar\HttpClient): Awaitable<T>) $send,
        (function(T, string): Response) $describe,
        ?(function(T): void) $discard = null,
    ): Awaitable<(T, Response)> {
        $limit = $this->getMaximumAttempts();
        $test = $this->retryCondition;
        $client = $this->client;
        $transport = $this->transportOptions();
        if (
            $transport !== shape() && $client is \Hacklar\ConfigurableHttpClient
        )
            $client = $client->withTransportOptions($transport);
        $stack = $this->buildHandlerStack();
        if ($deadline is nonnull && $client is \Hacklar\DeadlineHttpClient)
            $client = $client->withDeadline($deadline);
        for ($attempt = 1; ; $attempt++) {
            $attemptClient = $client;
            $perAttempt = $this->attemptTimeoutMs;
            if (
                $perAttempt is nonnull &&
                $attemptClient is \Hacklar\DeadlineHttpClient
            )
                $attemptClient =
                    $attemptClient->withDeadline(new HttpDeadline($perAttempt));
            $middleware = $stack === vec[]
                ? null
                : new MiddlewareHttpClient($attemptClient, $stack);
            try {
                $deadline?->remainingMilliseconds();
                $reply = await $send($middleware ?? $attemptClient);
            } catch (\Exception $failure) {
                $sentMethod = $middleware?->sentRequest()?->method() ?? $method;
                if (!self::delayFits(0, $deadline))
                    throw \Hacklar\HttpDeadline::timeout();
                if (
                    $attempt >= $limit ||
                    ($test is nonnull && !$test($failure, $this, $sentMethod))
                )
                    throw $failure;
                $delay = $this->retryDelayInMilliseconds($attempt, $failure);
                if (!self::delayFits($delay, $deadline)) throw $failure;
                if ($delay > 0) await \HH\Asio\usleep($delay * 1000);
                continue;
            }
            if (!self::delayFits(0, $deadline)) {
                if ($discard is nonnull) $discard($reply);
                throw \Hacklar\HttpDeadline::timeout();
            }
            try {
                $sent = $middleware?->sentRequest();
                $response = $describe($reply, $sent?->url() ?? $url);
                if ($response->successful()) return tuple($reply, $response);
                $failure = $response->toException();
                $shouldRetry = $test is null ||
                    $test($failure, $this, $sent?->method() ?? $method);
                if ($failure is null) return tuple($reply, $response);
                if ($attempt < $limit && $shouldRetry) {
                    $delay =
                        $this->retryDelayInMilliseconds($attempt, $failure);
                    if (self::delayFits($delay, $deadline)) {
                        if ($discard is nonnull) $discard($reply);
                        if ($delay > 0) await \HH\Asio\usleep($delay * 1000);
                        continue;
                    }
                }
                if ($limit > 1 && $this->retryThrow) throw $failure;
            } catch (\Throwable $error) {
                if ($discard is nonnull) $discard($reply);
                throw $error;
            }
            return tuple($reply, $response);
        }
    }

    // The transport options for each attempt.
    private function transportOptions(): \Hacklar\HttpTransportOptions {
        $options = shape();
        $verify = $this->verify;
        if ($verify is nonnull) $options['verify'] = $verify;
        $connect = $this->connectTimeout;
        if ($connect is nonnull && $connect > 0)
            $options['connect_timeout_ms'] = (int)Math\ceil($connect * 1000);
        $auth = $this->transportAuth;
        if ($auth is nonnull) $options['auth'] = $auth;
        return $options;
    }

    // The middleware each request passes through, outermost first: the
    // request attributes, the configured middleware, redirects, then the
    // stubs and handler in place of the transport, as Guzzle's handler
    // stack orders them.
    // Laravel's buildHandlerStack(): the typed middleware around the
    // transport, in Guzzle's handler-stack order.
    protected function buildHandlerStack(): vec<ClientMiddleware> {
        $stack = vec[];
        $attributes = $this->attributes;
        if (!C\is_empty($attributes))
            $stack[] = MiddlewareHttpClient::mapRequest(
                $request ==> $request->setRequestAttributes(
                    self::mergeRecursive($request->attributes(), $attributes),
                ),
            );
        $stack = Vec\concat($stack, $this->middleware);
        $redirects = $this->allowRedirects;
        if ($redirects !== false)
            $stack[] = self::redirectMiddleware(
                $redirects is bool ? shape() : $redirects,
            );
        if (
            !C\is_empty($this->stubCallbacks) ||
            $this->preventStrayRequests ||
            $this->handler is nonnull
        )
            $stack[] = $this->buildStubHandler();
        return $stack;
    }

    // Laravel's buildStubHandler(): fake responses, the fake handler and
    // the stray request check.
    protected function buildStubHandler(): ClientMiddleware {
        $stubs = $this->stubCallbacks;
        $handler = $this->handler;
        return async (Request $request, ClientRequestHandler $next) ==> {
            foreach ($stubs as $stub) {
                $response = await $stub($request);
                if ($response is nonnull) return $response;
            }
            if ($handler is nonnull) return await $handler($request);
            if (!$this->isAllowedRequestUrl($request->url()))
                throw new StrayRequestException($request->url());
            return await $next($request);
        };
    }

    // Guzzle's RedirectMiddleware: follows a 3xx response's Location up to
    // the maximum (5), over http and https. 303, and 301 or 302 unless
    // strict, turn other methods into a bodiless GET; a redirect to
    // another origin drops the Authorization and Cookie headers.
    private static function redirectMiddleware(
        RedirectOptions $settings,
    ): ClientMiddleware {
        $max = $settings['max'] ?? 5;
        $strict = $settings['strict'] ?? false;
        $protocols = $settings['protocols'] ?? vec['http', 'https'];
        return async (Request $request, ClientRequestHandler $next) ==> {
            $response = await $next($request);
            for ($count = 0; ; $count++) {
                $status = $response->status();
                $location = $response->header('Location');
                if (
                    $status < 300 ||
                    $status >= 400 ||
                    $status === 304 ||
                    $location === ''
                ) return $response;
                // Laravel converts Guzzle's TooManyRedirectsException to a
                // ConnectionException.
                if ($count >= $max) {
                    $response->close();
                    throw new ConnectionException(
                        'Will not follow more than '.(string)$max.' redirects',
                    );
                }
                $target = self::resolveUrl($request->url(), $location);
                $scheme = Str\lowercase(
                    (string)(\parse_url($target, \PHP_URL_SCHEME) ?? ''),
                );
                if (!C\contains($protocols, $scheme)) {
                    $response->close();
                    throw new HttpClientException(
                        'Redirect URI, '.
                        $target.
                        ', does not use one of the allowed redirect protocols: '.
                        Str\join($protocols, ', '),
                    );
                }
                list($headers, $body) = $request->transfer();
                $method = $request->method();
                if (
                    $status === 303 ||
                    (
                        $status <= 302 &&
                        !$strict &&
                        $method !== 'GET' &&
                        $method !== 'HEAD'
                    )
                ) {
                    $method = $method === 'HEAD' ? 'HEAD' : 'GET';
                    $body = null;
                    foreach ($headers as $name => $_)
                        if (
                            C\contains(
                                keyset['content-type', 'content-length'],
                                Str\lowercase($name),
                            )
                        ) unset($headers[$name]);
                }
                if (self::origin($target) !== self::origin($request->url())) {
                    foreach ($headers as $name => $_)
                        if (
                            C\contains(
                                keyset['authorization', 'cookie'],
                                Str\lowercase($name),
                            )
                        ) unset($headers[$name]);
                }
                $response->close();
                $request = (new Request($method, $target, $headers, $body))
                    ->setRequestAttributes($request->attributes());
                $response = await $next($request);
            }
        };
    }

    private static function origin(string $url): string {
        $parts = \parse_url($url);
        if (!($parts is KeyedContainer<_, _>)) return '';
        $scheme = Str\lowercase((string)(idx($parts, 'scheme') ?? ''));
        $port = idx($parts, 'port') ?? ($scheme === 'https' ? 443 : 80);
        return $scheme.
            '://'.
            Str\lowercase((string)(idx($parts, 'host') ?? '')).
            ':'.
            (string)$port;
    }

    // RFC 3986 reference resolution of a Location against the request URL.
    private static function resolveUrl(string $base, string $location): string {
        if (Regex\matches($location, re'/^[A-Za-z][A-Za-z0-9+.-]*:/')) {
            return $location;
        }
        $parts = \parse_url($base);
        $parts = $parts is KeyedContainer<_, _> ? dict($parts) : dict[];
        $scheme = (string)($parts['scheme'] ?? 'http');
        if (Str\starts_with($location, '//')) return $scheme.':'.$location;
        $authority = (string)($parts['host'] ?? '');
        $port = $parts['port'] ?? null;
        if ($port is nonnull) $authority .= ':'.(string)$port;
        $origin = $scheme.'://'.$authority;
        $path = (string)($parts['path'] ?? '/');
        if ($location === '') return $base;
        if (Str\starts_with($location, '?'))
            return $origin.$path.$location;
        if (Str\starts_with($location, '#'))
            return Str\split($base, '#', 2)[0].$location;
        if (!Str\starts_with($location, '/')) {
            $slash = Str\search_last($path, '/');
            $location = (
                $slash is null ? '/' : Str\slice($path, 0, $slash + 1)
            ).
                $location;
        }
        $split = Str\split($location, '?', 2);
        $segments = vec[];
        foreach (Str\split($split[0], '/') as $segment) {
            if ($segment === '.') continue;
            if ($segment === '..') {
                if (C\count($segments) > 1)
                    $segments = Vec\slice($segments, 0, C\count($segments) - 1);
                continue;
            }
            $segments[] = $segment;
        }
        $resolved = Str\join($segments, '/');
        if (!Str\starts_with($resolved, '/')) $resolved = '/'.$resolved;
        return $origin.$resolved.(C\count($split) > 1 ? '?'.$split[1] : '');
    }

    // The attempts a request may take: one, or the retries plus one.
    protected function getMaximumAttempts(): int {
        return Math\maxva(1, $this->attempts);
    }

    // The delay before the attempt after the given one.
    protected function retryDelayInMilliseconds(
        int $attempt,
        \Exception $exception,
    ): int {
        $delay = $this->backoff[$attempt - 1] ?? $this->retryDelay;
        return Math\maxva(
            0,
            $delay is int ? $delay : $delay($attempt, $exception),
        );
    }

    private static function delayFits(
        int $milliseconds,
        ?\Hacklar\HttpDeadline $deadline,
    ): bool {
        if ($deadline is null) return true;
        $left = $deadline->remainingNanoseconds();
        return $left > 0 && $milliseconds <= Math\int_div($left - 1, 1000000);
    }
    public function get(
        string $url,
        dict<string, string> $query = dict[],
    ): Awaitable<Response> {
        $this->requestQuery = $query;
        return $this->send('GET', $url);
    }

    public function head(
        string $url,
        ?dict<string, string> $query = null,
    ): Awaitable<Response> {
        $this->requestQuery = $query ?? dict[];
        return $this->send('HEAD', $url);
    }

    public function post(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        return $this->sendRequest('POST', $url, null, $data);
    }

    public function put(string $url, mixed $data = vec[]): Awaitable<Response> {
        return $this->sendRequest('PUT', $url, null, $data);
    }

    public function patch(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        return $this->sendRequest('PATCH', $url, null, $data);
    }

    public function query(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        return $this->sendRequest('QUERY', $url, null, $data);
    }

    public function delete(
        string $url,
        mixed $data = vec[],
    ): Awaitable<Response> {
        $empty = ($data is vec<_> || $data is dict<_, _>) && C\is_empty($data);
        return $this->sendRequest('DELETE', $url, null, $empty ? null : $data);
    }

    public function json(
        string $method,
        string $path,
        mixed $value,
    ): Awaitable<Response> {
        return $this->withHeaders(dict['Content-Type' => 'application/json'])
            ->send($method, $path, self::encodeJson($value));
    }
    public function form(
        string $path,
        dict<string, string> $values,
    ): Awaitable<Response> {
        return $this
            ->withHeaders(
                dict['Content-Type' => 'application/x-www-form-urlencoded'],
            )
            ->send('POST', $path, self::encode($values));
    }
    public function multipart(
        string $path,
        vec<\Hacklar\HttpPart> $parts,
    ): Awaitable<Response> {
        return $this->sendRequest('POST', $path, null, null, $parts);
    }

    private static async function encodeMultipart(
        vec<MultipartPart> $parts,
        ?HttpDeadline $deadline,
    ): Awaitable<PreparedRequestBody> {
        $boundary = \bin2hex(\HH\Lib\SecureRandom\string(24)) as string;
        $chunks = vec[];
        foreach ($parts as $part) {
            $name = $part['name'];
            $filename = $part['filename'] ?? null;
            foreach (vec[$name, $filename ?? ''] as $label)
                invariant(
                    !Regex\matches($label, re'/[\x00-\x1f\x7f"\\\\]/'),
                    'Invalid multipart name',
                );
            $disposition = 'form-data; name="'.$name.'"';
            if ($filename is nonnull)
                $disposition .= '; filename="'.$filename.'"';
            $headers = dict[
                'content-disposition' =>
                    tuple('Content-Disposition', $disposition),
            ];
            $type = $part['type'] ?? null;
            if ($type is nonnull) {
                invariant(
                    Regex\matches(
                        $type,
                        re'/^[a-zA-Z0-9.+_-]+\/[a-zA-Z0-9.+_-]+$/D',
                    ),
                    'Invalid multipart content type',
                );
                $headers['content-type'] = tuple('Content-Type', $type);
            }
            foreach ($part['headers'] ?? dict[] as $key => $value) {
                invariant(
                    Regex\matches(
                        $key,
                        re'/^[!#$%&\x27*+.^_\x60|~0-9A-Za-z-]+$/D',
                    ) &&
                        !Regex\matches($value, re'/[\x00-\x08\x0a-\x1f\x7f]/'),
                    'Invalid multipart header',
                );
                $headers[Str\lowercase($key)] = tuple($key, $value);
            }
            $contents = $part['contents'];
            if ($contents is IO\ReadHandle)
                $bytes =
                    await self::readMultipartContents($contents, $deadline);
            else $bytes = (string)$contents;
            $chunks[] = '--'.
                $boundary.
                "\r\n".
                Str\join(
                    Vec\map($headers, $header ==> $header[0].': '.$header[1]),
                    "\r\n",
                ).
                "\r\n\r\n".
                $bytes.
                "\r\n";
        }
        $chunks[] = '--'.$boundary."--\r\n";
        return
            shape('contents' => Str\join($chunks, ''), 'boundary' => $boundary);
    }

    private static async function readMultipartContents(
        IO\ReadHandle $file,
        ?HttpDeadline $deadline,
    ): Awaitable<string> {
        $timeout = $deadline?->remainingNanoseconds();
        if ($timeout is nonnull && $timeout <= 0) throw HttpDeadline::timeout();
        try {
            return await $file->readAllAsync(null, $timeout);
        } catch (OS\ErrnoException $error) {
            // HSL pipes can report a blocked read after the poll has timed out.
            if (
                $error->getErrno() === OS\Errno::ETIMEDOUT ||
                (
                    $error is OS\BlockingIOException &&
                    !self::delayFits(0, $deadline)
                )
            ) throw HttpDeadline::timeout();
            throw $error;
        }
    }
}
