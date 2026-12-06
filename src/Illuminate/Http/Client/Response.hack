namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Str, Vec};

case type ResponseCondition = bool | (function(Response): bool);
case type ResponseStatusCondition = int | (function(int, Response): bool);
type ResponseThrowCallback = (function(Response, RequestException): void);

final class Response {
  use \Illuminate\Http\Client\Concerns\DeterminesStatusCode;

  public static int $defaultJsonDecodingFlags = 0;

  private dict<string, string> $headerNames = dict[];
  private dict<string, vec<string>> $headers = dict[];
  private ?int $decodingFlags = null;
  private mixed $decoded = null;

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
      $this->decoded =
        \json_decode($this->body(), true, 512, $flags | \JSON_FB_HACK_ARRAYS);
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
        $value = $segment === '{first}' ? C\first($value) : C\last($value);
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
    return $this->failed() ? new RequestException($this) : null;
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
    if ($this->matchesStatus($statusCode)) throw new RequestException($this);
    return $this;
  }

  public function throwUnlessStatus(ResponseStatusCondition $statusCode): this {
    if (!$this->matchesStatus($statusCode)) throw new RequestException($this);
    return $this;
  }

  public function throwIfClientError(): this {
    return $this->clientError() ? $this->throw() : $this;
  }

  public function throwIfServerError(): this {
    return $this->serverError() ? $this->throw() : $this;
  }

  public function __toString(): string {
    return $this->body();
  }
}
