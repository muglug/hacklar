namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
case type RetryTimes = int | vec<int>;
case type RetryDelay = int | (function(int, \Exception): int);
type RetryWhen = (function(?\Exception, PendingRequest, string): bool);

final class PendingRequest {
    private bool $successOnly = false;
    private int $attempts = 1;
    private vec<int> $backoff = vec[];
    private RetryDelay $retryDelay = 0;
    private bool $retryThrow = true;
    private ?int $totalTimeoutMs = null;
    private ?RetryWhen $retryCondition = null;
    private ?ExceptionTruncation $truncateExceptionsAt = null;
    private dict<string, string> $defaults = dict[];
    public function __construct(
        private \Hacklar\HttpClient $client,
        private string $base,
    ) {
        invariant(
            Regex\matches($base, re'/^https?:\/\/[^\s?#]+$/D'),
            'Invalid base URL',
        );
    }
    public function withHeaders(dict<string, string> $headers): this {
        foreach ($headers as $name => $value)
            $this->defaults[Str\lowercase($name)] = $value;
        return $this;
    }
    public function withToken(string $token): this {
        return $this->withHeaders(dict['Authorization' => 'Bearer '.$token]);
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
    ): Awaitable<\Hacklar\StreamResponse> {
        $url = $this->url($path);
        $reply = await $this->attempt(
            $method,
            $client ==> \Hacklar\HttpStreams::open(
                $client,
                $method,
                $url,
                $this->defaults,
                $body,
            ),
            $response ==> $this->describeStream($response),
            (\Hacklar\StreamResponse $response) ==> $response['body']->close(),
        );
        if ($this->successOnly) {
            $response = $this->describeStream($reply);
            if (!$response->successful()) {
                $reply['body']->close();
                throw new RequestException(
                    $response,
                    $this->truncateExceptionsAt,
                );
            }
        }
        return $reply;
    }

    private function describeStream(
        \Hacklar\StreamResponse $response,
    ): Response {
        return $this->newResponse(shape(
            'status' => $response['status'],
            'headers' => $response['headers'],
            'body' => '',
        ));
    }

    public async function send(
        string $method,
        string $path,
        ?string $body = null,
    ): Awaitable<Response> {
        $url = $this->url($path);
        $reply = await $this->attempt(
            $method,
            async $client ==> $this->newResponse(
                await $client->request($method, $url, $this->defaults, $body),
            ),
            (Response $response) ==> $response,
        );
        if ($this->successOnly && !$reply->successful())
            throw new RequestException($reply, $this->truncateExceptionsAt);
        return $reply;
    }

    protected function newResponse(
        \Hacklar\ClientResponse $response,
    ): Response {
        $result = new Response($response);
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

    private async function attempt<T>(
        string $method,
        (function(\Hacklar\HttpClient): Awaitable<T>) $send,
        (function(T): Response) $describe,
        ?(function(T): void) $discard = null,
    ): Awaitable<T> {
        $limit = Math\maxva(1, $this->attempts);
        $test = $this->retryCondition;
        $client = $this->client;
        $timeout = $this->totalTimeoutMs;
        $deadline =
            $timeout is null ? null : new \Hacklar\HttpDeadline($timeout);
        if ($deadline is nonnull && $client is \Hacklar\DeadlineHttpClient)
            $client = $client->withDeadline($deadline);
        for ($attempt = 1; ; $attempt++) {
            try {
                $deadline?->remainingMilliseconds();
                $reply = await $send($client);
            } catch (\Exception $failure) {
                if (!self::delayFits(0, $deadline))
                    throw \Hacklar\HttpDeadline::timeout();
                if (
                    $attempt >= $limit ||
                    ($test is nonnull && !$test($failure, $this, $method))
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
            $response = $describe($reply);
            if ($response->successful()) return $reply;
            $failure = $response->toException();
            try {
                $shouldRetry = $test is null || $test($failure, $this, $method);
                if ($failure is null) return $reply;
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
            return $reply;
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
        if (!C\is_empty($query))
            $path .=
                (Str\contains($path, '?') ? '&' : '?').self::encode($query);
        return $this->send('GET', $path);
    }
    public function json(
        string $method,
        string $path,
        mixed $value,
    ): Awaitable<Response> {
        $encoded = \json_encode($value);
        invariant($encoded is string, 'Invalid JSON request body');
        return $this->withHeaders(dict['Content-Type' => 'application/json'])
            ->send($method, $path, $encoded);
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
                    Regex\matches(
                        $type,
                        re'/^[a-zA-Z0-9.+_-]+\/[a-zA-Z0-9.+_-]+$/D',
                    ),
                    'Invalid multipart content type',
                );
                $header .= "\r\nContent-Type: ".$type;
            }
            $chunks[] = '--'.
                $boundary.
                "\r\n".
                $header.
                "\r\n\r\n".
                $part['contents'].
                "\r\n";
        }
        $chunks[] = '--'.$boundary."--\r\n";
        return $this->withHeaders(
            dict['Content-Type' => 'multipart/form-data; boundary='.$boundary],
        )
            ->send('POST', $path, Str\join($chunks, ''));
    }
}
