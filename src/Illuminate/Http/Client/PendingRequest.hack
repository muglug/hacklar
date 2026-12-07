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
type PreparedRequestBody = shape(
    'contents' => ?string,
    ?'content_type' => string,
    ?'boundary' => string,
);

final class PendingRequest {
    use \Illuminate\Support\Traits\Conditionable;

    private bool $successOnly = false;
    private ?(function(Response, RequestException): void) $throwCallback = null;
    private dict<string, string> $queryParameters = dict[];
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

    public function throwIf(bool $condition): this {
        return $condition ? $this->throw() : $this;
    }

    public function throwUnless(bool $condition): this {
        return $this->throwIf(!$condition);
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
    public function withToken(string $token): this {
        return $this->withHeaders(dict['Authorization' => 'Bearer '.$token]);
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

    private function url(string $path): string {
        $path = self::withQuery(
            $this->expandUrlParameters($path),
            $this->queryParameters,
        );
        $base = $this->base;
        if ($base is null) {
            invariant(self::isHttpUrl($path), 'Expected an absolute HTTP URL');
            return $path;
        }
        invariant(
            Str\starts_with($path, '/') &&
                !Str\starts_with($path, '//') &&
                !Regex\matches($path, re'/[\x00-\x20\x7f\\\\#]/'),
            'Expected a local HTTP resource path',
        );
        return Str\trim_right($base, '/').$path;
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
        if ($this->successOnly && !$response->successful()) {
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
        string $path,
        ?string $body = null,
    ): Awaitable<Response> {
        return $this->sendRequest($method, $path, $body, null);
    }

    public function pool(
        (function(Pool): void) $configure,
        ?int $concurrency = 0,
    ): Awaitable<PoolResults> {
        return $this->groupFactory()->pool($configure, $concurrency);
    }

    public function batch((function(Batch): void) $configure): Batch {
        return $this->groupFactory()->batch($configure);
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

    private async function sendRequest(
        string $method,
        string $path,
        ?string $body,
        mixed $data,
        ?vec<MultipartPart> $parts = null,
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
        if ($this->successOnly && !$reply->successful())
            throw $this->failure($reply);
        return $reply;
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
        $limit = Math\maxva(1, $this->attempts);
        $test = $this->retryCondition;
        $client = $this->client;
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
            $middleware = $this->middleware === vec[]
                ? null
                : new MiddlewareHttpClient($attemptClient, $this->middleware);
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
                $delay = $this->delayFor($attempt, $failure);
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
                    $delay = $this->delayFor($attempt, $failure);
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

    private function delayFor(int $attempt, \Exception $failure): int {
        $delay = $this->backoff[$attempt - 1] ?? $this->retryDelay;
        return
            Math\maxva(0, $delay is int ? $delay : $delay($attempt, $failure));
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
        string $path,
        dict<string, string> $query = dict[],
    ): Awaitable<Response> {
        return $this->send('GET', self::withQuery($path, $query));
    }

    public function head(
        string $url,
        ?dict<string, string> $query = null,
    ): Awaitable<Response> {
        return $this->send('HEAD', self::withQuery($url, $query ?? dict[]));
    }

    private static function withQuery(
        string $path,
        dict<string, string> $query,
    ): string {
        if (!C\is_empty($query))
            $path .=
                (Str\contains($path, '?') ? '&' : '?').self::encode($query);
        return $path;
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
