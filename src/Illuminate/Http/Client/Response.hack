namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, IO, Str, Vec};
use type Illuminate\Support\Fluent;
use type Hacklar\HttpClientCookieJar;

case type ResponseCondition = bool | (function(Response): bool);
case type ResponseStatusCondition = int | (function(int, Response): bool);
type ResponseThrowCallback = (function(Response, RequestException): void);

final class Response {
    use \Illuminate\Http\Client\Concerns\DeterminesStatusCode;
    use \Illuminate\Support\Traits\Tappable;

    public static int $defaultJsonDecodingFlags = 0;

    private dict<string, string> $headerNames = dict[];
    private dict<string, vec<string>> $headers = dict[];
    private ?int $decodingFlags = null;
    private mixed $decoded = null;
    private ?ExceptionTruncation $truncateExceptionsAt = null;
    private ?HttpClientCookieJar $cookieJar = null;
    private ?IO\CloseableReadHandle $stream = null;

    public function __construct(
        private \Hacklar\ClientResponse $response,
        private ?string $requestUrl = null,
        ?HttpClientCookieJar $jar = null,
    ) {
        foreach ($response['headers'] ?? dict[] as $name => $values) {
            $key = Str\lowercase($name);
            $canonical = $this->headerNames[$key] ?? $name;
            $this->headerNames[$key] = $canonical;
            $this->headers[$canonical] =
                Vec\concat($this->headers[$canonical] ?? vec[], $values);
        }
        if ($jar is nonnull) {
            $this->captureCookies($jar);
            $this->cookieJar = clone $jar;
        }
    }

    public function body(): string {
        return $this->response['body'];
    }

    // Laravel's resource(): the body as a readable stream. A streamed
    // response gives its stream; a buffered one a handle over the body.
    public function resource(): IO\ReadHandle {
        return $this->stream ?? new IO\MemoryHandle($this->body());
    }

    // Dump the decoded JSON body (or the body when it is not JSON), or
    // one key of it.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dump(?string $key = null): this {
        $content = $this->body();
        $error = null;
        $json = \json_decode_with_error(
            $content,
            inout $error,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        );
        $value = $error is null ? $json : $content;
        \var_dump(
            $key is null ? $value : \Illuminate\Support\Arr::get($value, $key),
        );
        return $this;
    }

    // Dump the body and end the script.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dd(?string $key = null): noreturn {
        $this->dump($key);
        exit(1);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dumpHeaders(): this {
        \var_dump($this->headers());
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ddHeaders(): noreturn {
        $this->dumpHeaders();
        exit(1);
    }

    public static function fromStream(
        \Hacklar\StreamResponse $response,
        string $requestUrl,
    ): Response {
        $reply = new self(
            shape(
                'status' => $response['status'],
                'headers' => $response['headers'],
                'body' => '',
            ),
            $requestUrl,
        );
        $reply->stream = $response['body'];
        return $reply;
    }

    public function streamHandle(): ?IO\CloseableReadHandle {
        return $this->stream;
    }

    // Closes the undrained body stream, if any.
    public function close(): this {
        $this->stream?->close();
        return $this;
    }

    public function withStream(IO\CloseableReadHandle $stream): this {
        $copy = clone $this;
        $copy->stream = $stream;
        $copy->response['body'] = '';
        $copy->decodingFlags = null;
        $copy->decoded = null;
        return $copy;
    }

    public function transfer(): \Hacklar\ClientResponse {
        $reply = $this->response;
        $reply['headers'] = $this->headers;
        return $reply;
    }

    public async function bufferedTransfer(
    ): Awaitable<\Hacklar\ClientResponse> {
        $reply = $this->transfer();
        $stream = $this->stream;
        if ($stream is nonnull) {
            try {
                $reply['body'] = await $stream->readAllAsync();
            } finally {
                $stream->close();
            }
        }
        return $reply;
    }

    public function status(): int {
        return $this->response['status'];
    }

    public function reason(): string {
        $reason = $this->response['reason'] ?? '';
        return $reason !== ''
            ? $reason
            : \Hacklar\HttpStatusText::clientFallback($this->status());
    }

    public function getProtocolVersion(): string {
        return $this->response['protocol_version'] ?? '1.1';
    }

    // The URL the transport reports, else the URL of the request that got
    // this response (the last one after redirects), as Laravel's fake
    // transfer stats report it.
    public function effectiveUri(): ?string {
        $url = $this->handlerStats()['url'] ?? null;
        return $url is string ? $url : $this->requestUrl;
    }

    public function handlerStats(): dict<string, mixed> {
        return $this->response['handler_stats'] ?? dict[];
    }

    public function header(string $header): string {
        $name = $this->headerNames[Str\lowercase($header)] ?? null;
        return $name is null ? '' : Str\join($this->headers[$name], ', ');
    }

    public function headers(): dict<string, vec<string>> {
        return $this->headers;
    }

    public function withHeader(string $name, RequestHeaderValue $value): this {
        $copy = clone $this;
        $key = Str\lowercase($name);
        $canonical = $copy->headerNames[$key] ?? $name;
        $copy->headerNames[$key] = $canonical;
        $copy->headers[$canonical] = $value is string ? vec[$value] : $value;
        if ($key === 'set-cookie') $copy->cookieJar = null;
        return $copy;
    }

    public function cookies(): HttpClientCookieJar {
        $jar = $this->cookieJar;
        if ($jar is null) {
            $jar = new HttpClientCookieJar();
            $this->captureCookies($jar);
            $this->cookieJar = $jar;
        }
        return $jar;
    }

    private function captureCookies(HttpClientCookieJar $jar): void {
        $name = $this->headerNames['set-cookie'] ?? null;
        if ($name is null) return;
        $url = $this->effectiveUri() ?? $this->requestUrl;
        if ($url is nonnull) $jar->capture($url, $this->headers[$name]);
    }

    public function json(
        ?string $key = null,
        mixed $default = null,
        ?int $flags = null,
    ): mixed {
        $flags ??= self::$defaultJsonDecodingFlags;
        if ($this->decodingFlags !== $flags) {
            $this->decoded = \json_decode(
                $this->body(),
                true,
                512,
                $flags | \JSON_FB_HACK_ARRAYS,
            );
            $this->decodingFlags = $flags;
        }
        return $key is null
            ? $this->decoded
            : \Hacklar\DataPath::get($this->decoded, $key, $default);
    }

    // Top-level keys of the decoded JSON body.
    public function offsetExists(arraykey $offset): bool {
        $decoded = $this->json();
        return $decoded is KeyedContainer<_, _> &&
            ($decoded[$offset] ?? null) is nonnull;
    }

    public function offsetGet(arraykey $offset): mixed {
        $decoded = $this->json();
        return
            $decoded is KeyedContainer<_, _> ? $decoded[$offset] ?? null : null;
    }

    public function offsetSet(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ arraykey $offset, /* HAKANA_IGNORE[UnusedParameter] Laravel API. */ mixed $value): void {
        throw new \LogicException(
            'Response data may not be mutated using array access.',
        );
    }

    public function offsetUnset(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ arraykey $offset): void {
        throw new \LogicException(
            'Response data may not be mutated using array access.',
        );
    }

    public function object(?int $flags = null): mixed {
        return \json_decode(
            $this->body(),
            false,
            512,
            $flags ?? self::$defaultJsonDecodingFlags,
        );
    }

    public function collect(
        ?string $key = null,
        ?int $flags = null,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        $value = $this->json($key, null, $flags);
        if ($value is dict<_, _>)
            return new \Illuminate\Support\Collection($value);
        if ($value is vec<_>)
            return new \Illuminate\Support\Collection(dict($value));
        return new \Illuminate\Support\Collection(
            $value is null ? dict[] : dict[0 => $value],
        );
    }

    public function fluent(?string $key = null, ?int $flags = null): Fluent {
        return new Fluent($this->collect($key, $flags)->all());
    }

    public static function flushState(): void {
        self::$defaultJsonDecodingFlags = 0;
    }

    public function successful(): bool {
        return $this->status() >= 200 && $this->status() < 300;
    }

    public function redirect(): bool {
        return $this->status() >= 300 && $this->status() < 400;
    }

    public function failed(): bool {
        return $this->clientError() || $this->serverError();
    }

    public function clientError(): bool {
        return $this->status() >= 400 && $this->status() < 500;
    }

    public function serverError(): bool {
        return $this->status() >= 500;
    }

    public function onError((function(Response): void) $callback): this {
        if ($this->failed()) $callback($this);
        return $this;
    }

    public function toException(): ?RequestException {
        return $this->failed() ? $this->requestException() : null;
    }

    private function requestException(): RequestException {
        return new RequestException($this, $this->truncateExceptionsAt);
    }

    public function throw(?ResponseThrowCallback $callback = null): this {
        $exception = $this->toException();
        if ($exception is nonnull) {
            if ($callback is nonnull) $callback($this, $exception);
            throw $exception;
        }
        return $this;
    }

    public function throwIf(
        ResponseCondition $condition,
        ?ResponseThrowCallback $callback = null,
    ): this {
        $shouldThrow = $condition is bool ? $condition : $condition($this);
        return $shouldThrow ? $this->throw($callback) : $this;
    }

    public function throwUnless(ResponseCondition $condition): this {
        $allowed = $condition is bool ? $condition : $condition($this);
        return $this->throwIf(!$allowed);
    }

    private function matchesStatus(ResponseStatusCondition $statusCode): bool {
        return $statusCode is int
            ? $this->status() === $statusCode
            : $statusCode($this->status(), $this);
    }

    public function throwIfStatus(ResponseStatusCondition $statusCode): this {
        if ($this->matchesStatus($statusCode)) throw $this->requestException();
        return $this;
    }

    public function throwUnlessStatus(
        ResponseStatusCondition $statusCode,
    ): this {
        if (!$this->matchesStatus($statusCode)) throw $this->requestException();
        return $this;
    }

    public function throwIfClientError(): this {
        return $this->clientError() ? $this->throw() : $this;
    }

    public function throwIfServerError(): this {
        return $this->serverError() ? $this->throw() : $this;
    }

    public function truncateExceptionsAt(int $length): this {
        $this->truncateExceptionsAt = $length;
        return $this;
    }

    public function dontTruncateExceptions(): this {
        $this->truncateExceptionsAt = false;
        return $this;
    }

    public function __toString(): string {
        return $this->body();
    }
}
