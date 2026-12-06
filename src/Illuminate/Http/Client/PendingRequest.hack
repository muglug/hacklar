namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
final class PendingRequest {
  private bool $successOnly = false;
  private int $attempts = 1;
  private vec<int> $delaysMs = vec[0];
  private ?int $totalTimeoutMs = null;
  private ?(function(\Exception, int): bool) $retryCondition = null;
  private dict<string, string> $defaults = dict[];
  public function __construct(
    private \Lara\HttpClient $client,
    private string $base,
  ) {
    invariant(
      Regex\matches($base, re'/^https?:\/\/[^\s?#]+$/D'),
      'Invalid base URL',
    );
  }
  public function withHeaders(dict<string, string> $headers): this {
    $next = clone $this;
    foreach ($headers as $name => $value)
      $next->defaults[Str\lowercase($name)] = $value;
    return $next;
  }
  public function withToken(string $token): this {
    return $this->withHeaders(dict['Authorization' => 'Bearer '.$token]);
  }
  public function retry(
    int $attempts,
    int $delayMs,
    int ...$moreDelaysMs
  ): this {
    $delays = Vec\concat(vec[$delayMs], $moreDelaysMs);
    invariant(
      $attempts >= 1 &&
        $attempts <= 20 &&
        C\every($delays, $delay ==> $delay >= 0 && $delay <= 60000),
      'Invalid HTTP retry settings',
    );
    $next = clone $this;
    $next->attempts = $attempts;
    $next->delaysMs = $delays;
    return $next;
  }
  public function retryWhen((function(\Exception, int): bool) $test): this {
    $next = clone $this;
    $next->retryCondition = $test;
    return $next;
  }
  public function totalTimeout(int $milliseconds): this {
    invariant($milliseconds >= 0, 'HTTP total timeout must be non-negative');
    $next = clone $this;
    $next->totalTimeoutMs = $milliseconds === 0 ? null : $milliseconds;
    return $next;
  }
  private static function encode(dict<string, string> $values): string {
    $items = vec[];
    foreach ($values as $key => $value)
      $items[] = \rawurlencode($key).'='.\rawurlencode($value);
    return Str\join($items, '&');
  }
  public function ensureSuccessful(): this {
    $next = clone $this;
    $next->successOnly = true;
    return $next;
  }

  private function url(string $path): string {
    invariant(
      Str\starts_with($path, '/') &&
        !Str\starts_with($path, '//') &&
        !Regex\matches($path, re'/[\x00-\x20\x7f\\\\#]/'),
      'Expected a local HTTP resource path',
    );
    return Str\trim_right($this->base, '/').$path;
  }

  public async function open(
    string $method,
    string $path,
    ?string $body = null,
  ): Awaitable<\Lara\StreamResponse> {
    $url = $this->url($path);
    $reply = await $this->attempt(
      $method,
      $client ==>
        \Lara\HttpStreams::open($client, $method, $url, $this->defaults, $body),
      (\Lara\StreamResponse $response) ==> shape(
        'status' => $response['status'],
        'headers' => $response['headers'],
        'body' => '',
      ),
      (\Lara\StreamResponse $response) ==> $response['body']->close(),
    );
    if (
      $this->successOnly &&
      !\Illuminate\Http\Client\RequestException::isSuccessful($reply['status'])
    ) {
      $reply['body']->close();
      throw new \Illuminate\Http\Client\RequestException(shape(
        'status' => $reply['status'],
        'headers' => $reply['headers'],
        'body' => '',
      ));
    }
    return $reply;
  }

  public async function send(
    string $method,
    string $path,
    ?string $body = null,
  ): Awaitable<\Lara\ClientResponse> {
    $url = $this->url($path);
    $reply = await $this->attempt(
      $method,
      $client ==> $client->request($method, $url, $this->defaults, $body),
      (\Lara\ClientResponse $response) ==> $response,
    );
    if (
      $this->successOnly &&
      !\Illuminate\Http\Client\RequestException::isSuccessful($reply['status'])
    )
      throw new \Illuminate\Http\Client\RequestException($reply);
    return $reply;
  }

  private async function attempt<T>(
    string $method,
    (function(\Lara\HttpClient): Awaitable<T>) $send,
    (function(T): \Lara\ClientResponse) $describe,
    ?(function(T): void) $discard = null,
  ): Awaitable<T> {
    $safe =
      C\contains(keyset['GET', 'HEAD', 'OPTIONS', 'PUT', 'DELETE'], $method) ||
      Str\trim($this->defaults['idempotency-key'] ?? '') !== '';
    $limit = $safe ? $this->attempts : 1;
    $test = $this->retryCondition;
    $client = $this->client;
    $timeout = $this->totalTimeoutMs;
    $deadline = $timeout is null ? null : new \Lara\HttpDeadline($timeout);
    if ($deadline is nonnull && $client is \Lara\DeadlineHttpClient)
      $client = $client->withDeadline($deadline);
    for ($attempt = 1; ; $attempt++) {
      $delay =
        $this->delaysMs[Math\minva($attempt - 1, C\count($this->delaysMs) - 1)];
      try {
        $deadline?->remainingMilliseconds();
        $reply = await $send($client);
      } catch (\Exception $failure) {
        if (!self::delayFits(0, $deadline)) throw \Lara\HttpDeadline::timeout();
        if (
          $attempt >= $limit ||
          ($test is nonnull && !$test($failure, $attempt)) ||
          !self::delayFits($delay, $deadline)
        )
          throw $failure;
        if ($delay > 0) await \HH\Asio\usleep($delay * 1000);
        continue;
      }
      if (!self::delayFits(0, $deadline)) {
        if ($discard is nonnull) $discard($reply);
        throw \Lara\HttpDeadline::timeout();
      }
      if ($attempt >= $limit) return $reply;
      try {
        $delay = $this->responseDelay(
          $describe($reply),
          $attempt,
          $delay,
          $test,
          $deadline,
        );
      } catch (\Throwable $error) {
        if ($discard is nonnull) $discard($reply);
        throw $error;
      }
      if ($delay is null || !self::delayFits($delay, $deadline)) return $reply;
      if ($discard is nonnull) $discard($reply);
      if ($delay > 0) await \HH\Asio\usleep($delay * 1000);
    }
  }

  private static function delayFits(
    int $milliseconds,
    ?\Lara\HttpDeadline $deadline,
  ): bool {
    if ($deadline is null) return true;
    $left = $deadline->remainingNanoseconds();
    return $left > 0 && $milliseconds <= Math\int_div($left - 1, 1000000);
  }

  private function responseDelay(
    \Lara\ClientResponse $response,
    int $attempt,
    int $backoffMs,
    ?(function(\Exception, int): bool) $test,
    ?\Lara\HttpDeadline $deadline,
  ): ?int {
    $status = $response['status'];
    if (\Illuminate\Http\Client\RequestException::isSuccessful($status))
      return null;
    $allowed = $test is null
      ? C\contains(keyset[408, 429, 500, 502, 503, 504], $status)
      : $test(
          new \Illuminate\Http\Client\RequestException($response),
          $attempt,
        );
    if (!$allowed) return null;
    $retryAfter = self::retryAfterSeconds($response);
    if ($retryAfter <= Math\int_div($backoffMs, 1000)) return $backoffMs;
    if ($retryAfter > Math\int_div(Math\INT64_MAX, 1000000)) return null;
    if ($deadline is nonnull) return $retryAfter * 1000;
    $client = $this->client;
    $limit = $client is \Lara\HttpClientTimeout
      ? $client->timeoutSeconds()
      : \Lara\HttpClientTimeout::DEFAULT_SECONDS;
    return $retryAfter <= $limit ? $retryAfter * 1000 : null;
  }

  private static function retryAfterSeconds(
    \Lara\ClientResponse $response,
  ): int {
    if (!C\contains(keyset[429, 503], $response['status'])) return 0;
    foreach ($response['headers'] ?? dict[] as $name => $values) {
      if (Str\lowercase($name) !== 'retry-after') continue;
      $value = Str\trim($values[0] ?? '');
      if (Regex\matches($value, re'/^[0-9]+$/D')) return (int)$value;
      if (
        !Regex\matches(
          $value,
          re'/^(?:[A-Za-z]+, [0-9]{2}(?: [A-Za-z]{3} [0-9]{4}|-[A-Za-z]{3}-[0-9]{2}) [0-9]{2}:[0-9]{2}:[0-9]{2} GMT|[A-Za-z]{3} [A-Za-z]{3} [ 0-9][0-9] [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4})$/D',
        )
      )
        return 0;
      $date =
        \strtotime(Str\ends_with($value, ' GMT') ? $value : $value.' GMT');
      return $date is int ? Math\maxva(0, $date - \time()) : 0;
    }
    return 0;
  }
  public function get(
    string $path,
    dict<string, string> $query = dict[],
  ): Awaitable<\Lara\ClientResponse> {
    if (!C\is_empty($query))
      $path .= (Str\contains($path, '?') ? '&' : '?').self::encode($query);
    return $this->send('GET', $path);
  }
  public function json(
    string $method,
    string $path,
    mixed $value,
  ): Awaitable<\Lara\ClientResponse> {
    $encoded = \json_encode($value);
    invariant($encoded is string, 'Invalid JSON request body');
    return $this->withHeaders(dict['Content-Type' => 'application/json'])
      ->send($method, $path, $encoded);
  }
  public function form(
    string $path,
    dict<string, string> $values,
  ): Awaitable<\Lara\ClientResponse> {
    return $this
      ->withHeaders(dict['Content-Type' => 'application/x-www-form-urlencoded'])
      ->send('POST', $path, self::encode($values));
  }
  public function multipart(
    string $path,
    vec<\Lara\HttpPart> $parts,
  ): Awaitable<\Lara\ClientResponse> {
    $boundary = \bin2hex(\HH\Lib\SecureRandom\string(24));
    $chunks = vec[];
    foreach ($parts as $part) {
      $name = $part['name'];
      $filename = $part['filename'] ?? null;
      foreach (vec[$name, $filename ?? ''] as $label)
        invariant(
          !Regex\matches($label, re'/[\x00-\x1f\x7f"\\\\]/'),
          'Invalid multipart name',
        );
      $header = 'Content-Disposition: form-data; name="'.$name.'"';
      if ($filename is nonnull) $header .= '; filename="'.$filename.'"';
      $type = $part['type'] ?? null;
      if ($type is nonnull) {
        invariant(
          Regex\matches($type, re'/^[a-zA-Z0-9.+_-]+\/[a-zA-Z0-9.+_-]+$/D'),
          'Invalid multipart content type',
        );
        $header .= "\r\nContent-Type: ".$type;
      }
      $chunks[] =
        '--'.$boundary."\r\n".$header."\r\n\r\n".$part['contents']."\r\n";
    }
    $chunks[] = '--'.$boundary."--\r\n";
    return $this->withHeaders(
      dict['Content-Type' => 'multipart/form-data; boundary='.$boundary],
    )
      ->send('POST', $path, Str\join($chunks, ''));
  }
}
