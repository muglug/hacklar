namespace Lara;

use namespace HH\Lib\{File, IO, Math, Regex, Str};

type ClientResponse = shape(
  'status' => int,
  'body' => string,
  ?'headers' => dict<string, vec<string>>,
);

interface HttpClient {
  public function request(
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
  ): Awaitable<ClientResponse>;
}

interface HttpClientTimeout {
  const int DEFAULT_SECONDS = 15;

  public function timeoutSeconds(): int;
}

interface DeadlineHttpClient extends HttpClient {
  public function withDeadline(HttpDeadline $deadline): HttpClient;
}

type StreamResponse = shape(
  'status' => int,
  'headers' => dict<string, vec<string>>,
  'body' => IO\CloseableReadHandle,
);
interface StreamingHttpClient {
  public function open(
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
  ): Awaitable<StreamResponse>;
}

abstract final class HttpStreams {
  public static async function open(
    HttpClient $client,
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
  ): Awaitable<StreamResponse> {
    if ($client is StreamingHttpClient)
      return await $client->open($method, $url, $headers, $body);
    $reply = await $client->request($method, $url, $headers, $body);
    return shape(
      'status' => $reply['status'],
      'headers' => $reply['headers'] ?? dict[],
      'body' => new IO\MemoryHandle($reply['body']),
    );
  }
}

final class HttpStatusError extends \RuntimeException {
  public function __construct(public ClientResponse $response) {
    parent::__construct('Unexpected HTTP status '.(string)$response['status']);
  }

  public static function isSuccessful(int $status): bool {
    return $status >= 200 && $status < 300;
  }
}

final class HttpTransportError extends \RuntimeException {
  public function timedOut(): bool {
    return $this->getCode() === \CURLE_OPERATION_TIMEDOUT;
  }
}

type AwsSigning = shape(
  'origin' => string,
  'region' => string,
  'service' => string,
  ?'access_key' => string,
  ?'secret' => string,
  ?'token' => string,
  ?'credentials' => AwsCredentialChain,
);

final class CurlClient
  implements DeadlineHttpClient, StreamingHttpClient, HttpClientTimeout {
  const int POLL_INTERVAL_MS = 5;
  private ?HttpDeadline $deadline = null;

  public function __construct(
    private ?AwsSigning $signing = null,
    private int $timeout = HttpClientTimeout::DEFAULT_SECONDS,
    private ?string $unixSocket = null,
    private bool $metadata = false,
  ) {}
  public function timeoutSeconds(): int {
    return $this->timeout;
  }

  public function withDeadline(HttpDeadline $deadline): this {
    $current = $this->deadline;
    if ($current is nonnull && $current->earlierThan($deadline)) return $this;
    $next = clone $this;
    $next->deadline = $deadline;
    return $next;
  }

  public function request(
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
  ): Awaitable<ClientResponse> {
    return $this->transfer($method, $url, $headers, $body, null);
  }
  public function stream(
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
    (function(int, string): void) $receive,
  ): Awaitable<ClientResponse> {
    return $this->transfer($method, $url, $headers, $body, $receive);
  }
  public async function upload(
    string $url,
    dict<string, string> $headers,
    File\ReadHandle $file,
  ): Awaitable<ClientResponse> {
    $offset = $file->tell();
    $size = $file->getSize() - $offset;
    invariant($size >= 0, 'Invalid upload cursor');
    $hash = \hash_init('sha256') as resource;
    try {
      while (true) {
        $chunk = await $file->readAllowPartialSuccessAsync(65536);
        if ($chunk === '') break;
        \hash_update($hash, $chunk);
      }
    } finally {
      $file->seek($offset);
    }
    return await $this->transfer('PUT', $url, $headers, null, null, shape(
      'file' => $file,
      'size' => $size,
      'hash' => \hash_final($hash) as string,
    ));
  }
  public async function open(
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
  ): Awaitable<StreamResponse> {
    $handle = await $this->configure($method, $url, $headers, $body, null);
    return
      await CurlResponseBody::open($handle, $this->timeout, $this->deadline);
  }

  private async function configure(
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
    ?shape('file' => File\ReadHandle, 'size' => int, 'hash' => string) $upload =
      null,
  ): Awaitable<resource> {
    invariant(Regex\matches($method, re'/^[A-Z]+$/D'), 'Invalid HTTP method');
    invariant(
      Str\starts_with($url, 'https://') || Str\starts_with($url, 'http://'),
      'Expected an HTTP URL',
    );
    $sign = $this->signing;
    $credentials = null;
    if ($sign is nonnull) {
      invariant(
        Str\starts_with($url, $sign['origin'].'/'),
        'Unexpected AWS request origin',
      );
      $credentials = await $this->credentials($sign);
      $headers['x-amz-content-sha256'] =
        $upload['hash'] ?? (\hash('sha256', $body ?? '') as string);
      if ($credentials['token'] !== '')
        $headers['x-amz-security-token'] = $credentials['token'];
    }
    $lines = vec[];
    foreach ($headers as $key => $value) {
      invariant(
        Regex\matches($key, re'/^[A-Za-z0-9-]+$/D') &&
          !Regex\matches($value, re'/[\x00-\x1f\x7f]/'),
        'Invalid HTTP header',
      );
      $lines[] = $key.': '.$value;
    }
    $connectMs =
      Math\minva(5000, $this->deadline?->remainingMilliseconds() ?? 5000);
    $handle = \curl_init($url) as resource;
    try {
      invariant(
        \curl_setopt_array($handle, dict[
          \CURLOPT_CUSTOMREQUEST => $method,
          \CURLOPT_NOBODY => $method === 'HEAD',
          \CURLOPT_CONNECTTIMEOUT_MS => $connectMs,
          \CURLOPT_TIMEOUT => $this->timeout,
          \CURLOPT_RETURNTRANSFER => true,
          \CURLOPT_HEADER => false,
          \CURLOPT_FOLLOWLOCATION => false,
          \CURLOPT_HTTPHEADER => $lines,
        ]),
        'Cannot configure HTTP client',
      );
      if ($this->metadata)
        invariant(
          \curl_setopt_array($handle, dict[
            \CURLOPT_PROXY => '',
            \CURLOPT_MAXFILESIZE => 1048576,
          ]),
          'Cannot configure AWS metadata client',
        );
      if ($this->unixSocket is nonnull)
        invariant(
          \curl_setopt($handle, \CURLOPT_UNIX_SOCKET_PATH, $this->unixSocket),
          "Cannot configure Unix socket",
        );
      if ($sign is nonnull && $credentials is nonnull) {
        invariant(
          \curl_setopt_array($handle, dict[
            \CURLOPT_AWS_SIGV4 =>
              'aws:amz:'.$sign['region'].':'.$sign['service'],
            \CURLOPT_USERPWD =>
              $credentials['access_key'].':'.$credentials['secret'],
          ]),
          'Cannot configure AWS signing',
        );
      }
      if ($body is nonnull)
        invariant(
          \curl_setopt($handle, \CURLOPT_POSTFIELDS, $body),
          'Cannot set body',
        );
      if ($upload is nonnull) {
        $file = $upload['file'];
        invariant(
          \curl_setopt_array($handle, dict[
            \CURLOPT_UPLOAD => true,
            \CURLOPT_INFILESIZE => $upload['size'],
            \CURLOPT_READFUNCTION => (resource $_, mixed $_file, int $count) ==>
              $file->readImpl($count),
          ]),
          'Cannot configure HTTP upload',
        );
      }
      return $handle;
    } catch (\Throwable $error) {
      \curl_close($handle);
      throw $error;
    }
  }

  private async function transfer(
    string $method,
    string $url,
    dict<string, string> $headers,
    ?string $body,
    ?(function(int, string): void) $receive,
    ?shape('file' => File\ReadHandle, 'size' => int, 'hash' => string) $upload =
      null,
  ): Awaitable<ClientResponse> {
    $handle = await $this->configure($method, $url, $headers, $body, $upload);
    try {
      $fields = new \HH\Lib\Ref<dict<string, vec<string>>>(dict[]);
      invariant(
        \curl_setopt($handle, \CURLOPT_HEADERFUNCTION, (
          resource $_,
          string $line,
        ) ==> {
          if (Str\starts_with($line, 'HTTP/')) $fields->value = dict[];
          else {
            $parts = Str\split($line, ':', 2);
            $value = $parts[1] ?? null;
            if ($value is nonnull) {
              $name = Str\lowercase($parts[0]);
              $values = $fields->value[$name] ?? vec[];
              $values[] = Str\trim($value);
              $fields->value[$name] = $values;
            }
          }
          return Str\length($line);
        }),
        'Cannot capture HTTP headers',
      );
      if ($receive is nonnull)
        invariant(
          \curl_setopt_array($handle, dict[
            \CURLOPT_TIMEOUT => 0,
            \CURLOPT_LOW_SPEED_TIME => $this->timeout,
            \CURLOPT_LOW_SPEED_LIMIT => 1,
            \CURLOPT_WRITEFUNCTION => (resource $h, string $chunk) ==> {
              $receive(\curl_getinfo($h, \CURLINFO_HTTP_CODE) as int, $chunk);
              return Str\length($chunk);
            },
          ]),
          'Cannot configure HTTP stream',
        );
      $deadline = $this->deadline;
      if ($deadline is nonnull) {
        $timeoutMs = $deadline->remainingMilliseconds();
        if (
          $this->timeout > 0 && $this->timeout <= Math\int_div($timeoutMs, 1000)
        ) {
          $timeoutMs = $this->timeout * 1000;
          $attemptDeadline = new HttpDeadline($timeoutMs);
          if ($attemptDeadline->earlierThan($deadline))
            $deadline = $attemptDeadline;
        }
        invariant(
          \curl_setopt($handle, \CURLOPT_TIMEOUT_MS, $timeoutMs),
          'Cannot configure the HTTP deadline',
        );
      }
      await self::perform($handle, $deadline);
      return shape(
        'headers' => $fields->value,
        'status' => \curl_getinfo($handle, \CURLINFO_HTTP_CODE) as int,
        'body' =>
          $receive is null ? (string)\curl_multi_getcontent($handle) : '',
      );
    } finally {
      \curl_close($handle);
    }
  }
  private async function credentials(
    AwsSigning $signing,
  ): Awaitable<AwsCredentials> {
    $deadline = $this->deadline;
    if ($deadline is null)
      return await AwsCredentialChain::forSigning($signing);
    try {
      return await Tasks::timeout(
        $deadline->remainingMilliseconds(),
        $_ ==> AwsCredentialChain::forSigning($signing),
      );
    } catch (TaskTimeout $_) {
      throw HttpDeadline::timeout();
    }
  }

  private static async function perform(
    resource $handle,
    ?HttpDeadline $deadline,
  ): Awaitable<void> {
    $multi = \curl_multi_init();
    try {
      invariant(
        \curl_multi_add_handle($multi, $handle) === \CURLM_OK,
        'Cannot start HTTP transfer',
      );
      $active = 0;
      do {
        $deadline?->remainingMilliseconds();
        $code = \curl_multi_exec($multi, inout $active);
        if ($code === \CURLM_CALL_MULTI_PERFORM) continue;
        invariant($code === \CURLM_OK, 'HTTP transport failed');
        if ($active === 0) break;
        // Poll cooperatively on the pinned runtime, where curl_multi_await
        // can stall while socket events are dispatched.
        $waitMs = Math\minva(
          self::POLL_INTERVAL_MS,
          $deadline?->remainingMilliseconds() ?? self::POLL_INTERVAL_MS,
        );
        await \HH\Asio\usleep($waitMs * 1000);
      } while (true);
      $left = 0;
      $info = \curl_multi_info_read($multi, inout $left);
      invariant($left === 0, 'Unexpected extra HTTP completion');
      self::checkTransfer($handle, $info);
      $deadline?->remainingMilliseconds();
    } finally {
      \curl_multi_remove_handle($multi, $handle);
      \curl_multi_close($multi);
    }
  }

  public static function checkTransfer(resource $handle, mixed $info): void {
    $code = $info is dict<_, _> ? ($info['result'] ?? null) : null;
    if ($code === \CURLE_OK) return;
    throw new HttpTransportError(
      'HTTP transfer failed: '.(string)\curl_error($handle),
      $code is int ? $code : \CURLE_FAILED_INIT,
    );
  }
}
