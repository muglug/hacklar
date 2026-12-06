namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Str, Vec};

case type ResponseCondition = bool | (function(Response): bool);
case type ResponseStatusCondition = int | (function(int, Response): bool);
type ResponseThrowCallback = (function(Response, RequestException): void);

final class Response {
    use \Illuminate\Http\Client\Concerns\DeterminesStatusCode;

    public static int $defaultJsonDecodingFlags = 0;

    private static dict<int, string> $reasonPhrases = dict[
        100 => 'Continue',
        101 => 'Switching Protocols',
        102 => 'Processing',
        200 => 'OK',
        201 => 'Created',
        202 => 'Accepted',
        203 => 'Non-Authoritative Information',
        204 => 'No Content',
        205 => 'Reset Content',
        206 => 'Partial Content',
        207 => 'Multi-status',
        208 => 'Already Reported',
        300 => 'Multiple Choices',
        301 => 'Moved Permanently',
        302 => 'Found',
        303 => 'See Other',
        304 => 'Not Modified',
        305 => 'Use Proxy',
        306 => 'Switch Proxy',
        307 => 'Temporary Redirect',
        308 => 'Permanent Redirect',
        400 => 'Bad Request',
        401 => 'Unauthorized',
        402 => 'Payment Required',
        403 => 'Forbidden',
        404 => 'Not Found',
        405 => 'Method Not Allowed',
        406 => 'Not Acceptable',
        407 => 'Proxy Authentication Required',
        408 => 'Request Time-out',
        409 => 'Conflict',
        410 => 'Gone',
        411 => 'Length Required',
        412 => 'Precondition Failed',
        413 => 'Request Entity Too Large',
        414 => 'Request-URI Too Large',
        415 => 'Unsupported Media Type',
        416 => 'Requested range not satisfiable',
        417 => 'Expectation Failed',
        418 => "I'm a teapot",
        422 => 'Unprocessable Entity',
        423 => 'Locked',
        424 => 'Failed Dependency',
        425 => 'Unordered Collection',
        426 => 'Upgrade Required',
        428 => 'Precondition Required',
        429 => 'Too Many Requests',
        431 => 'Request Header Fields Too Large',
        451 => 'Unavailable For Legal Reasons',
        500 => 'Internal Server Error',
        501 => 'Not Implemented',
        502 => 'Bad Gateway',
        503 => 'Service Unavailable',
        504 => 'Gateway Time-out',
        505 => 'HTTP Version not supported',
        506 => 'Variant Also Negotiates',
        507 => 'Insufficient Storage',
        508 => 'Loop Detected',
        510 => 'Not Extended',
        511 => 'Network Authentication Required',
    ];

    private dict<string, string> $headerNames = dict[];
    private dict<string, vec<string>> $headers = dict[];
    private ?int $decodingFlags = null;
    private mixed $decoded = null;
    private ?ExceptionTruncation $truncateExceptionsAt = null;

    public function __construct(private \Lara\ClientResponse $response) {
        foreach ($response['headers'] ?? dict[] as $name => $values) {
            $key = Str\lowercase($name);
            $canonical = $this->headerNames[$key] ?? $name;
            $this->headerNames[$key] = $canonical;
            $this->headers[$canonical] =
                Vec\concat($this->headers[$canonical] ?? vec[], $values);
        }
    }

    public function body(): string {
        return $this->response['body'];
    }

    public function status(): int {
        return $this->response['status'];
    }

    public function reason(): string {
        $reason = $this->response['reason'] ?? '';
        return $reason !== ''
            ? $reason
            : (self::$reasonPhrases[$this->status()] ?? '');
    }

    public function getProtocolVersion(): string {
        return $this->response['protocol_version'] ?? '1.1';
    }

    public function effectiveUri(): ?string {
        $url = $this->handlerStats()['url'] ?? null;
        return $url is string ? $url : null;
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
            : self::jsonValue($this->decoded, Str\split($key, '.'), $default);
    }

    public function object(?int $flags = null): mixed {
        return \json_decode(
            $this->body(),
            false,
            512,
            $flags ?? self::$defaultJsonDecodingFlags,
        );
    }

    private static function jsonValue(
        mixed $value,
        vec<string> $path,
        mixed $default = null,
    ): mixed {
        foreach ($path as $position => $segment) {
            if ($segment === '*') {
                if (!($value is vec<_> || $value is dict<_, _>))
                    return self::defaultValue($default);

                $remaining = Vec\drop($path, $position + 1);
                $collapse = C\contains($remaining, '*');
                $result = vec[];
                foreach ($value as $item) {
                    $matched = self::jsonValue($item, $remaining);
                    if (!$collapse) {
                        $result[] = $matched;
                    } else if ($matched is vec<_>) {
                        foreach ($matched as $entry)
                            $result[] = $entry;
                    }
                }
                return $result;
            }

            if ($segment === '{first}' || $segment === '{last}') {
                if (!($value is vec<_> || $value is dict<_, _>))
                    throw new \InvalidArgumentException(
                        'Items cannot be represented by a scalar value.',
                    );
                if (C\is_empty($value)) return self::defaultValue($default);
                $value =
                    $segment === '{first}' ? C\first($value) : C\last($value);
                continue;
            }
            if (
                $segment === '\\*' ||
                $segment === '\\{first}' ||
                $segment === '\\{last}'
            )
                $segment = Str\slice($segment, 1);
            if ($value is dict<_, _> && C\contains_key($value, $segment)) {
                $value = $value[$segment];
                continue;
            }
            $index = (int)$segment;
            if (
                (string)$index === $segment &&
                ($value is vec<_> || $value is dict<_, _>) &&
                C\contains_key($value, $index)
            ) {
                $value = $value[$index];
                continue;
            }
            return self::defaultValue($default);
        }
        return $value;
    }

    private static function defaultValue(mixed $default): mixed {
        if (!($default is \Closure)) return $default;
        /* HH_FIXME[4009] The closure signature is erased by the mixed default. */
        return $default();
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
