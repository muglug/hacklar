namespace Laravel\Tracing;

use namespace HH\Lib\{C, Regex, SecureRandom, Str};
type TraceFields = dict<string, arraykey>;

final class Trace {
    public string $id;
    public bool $sampled;
    public ?string $parent = null;
    public vec<dict<string, mixed>> $spans = vec[];

    public function __construct(string $incoming, float $rate) {
        invariant(
            $rate >= 0.0 && $rate <= 1.0,
            'Trace sample rate must be between 0 and 1',
        );
        if (
            Regex\matches(
                $incoming,
                re'/^00-[0-9a-f]{32}-[0-9a-f]{16}-[0-9a-f]{2}$/D',
            )
        ) {
            $parts = Str\split($incoming, '-');
            if (
                $parts[1] !== Str\repeat('0', 32) &&
                $parts[2] !== Str\repeat('0', 16)
            ) {
                $this->id = $parts[1];
                $this->parent = $parts[2];
                $this->sampled = ((int)\hexdec($parts[3]) & 1) === 1;
                return;
            }
        }
        $this->id = \bin2hex(SecureRandom\string(16)) as string;
        $this->sampled =
            (int)\hexdec(Str\slice($this->id, 0, 8)) < $rate * 4294967296.0;
    }
}

final class Span {
    public string $id;
    private int $start;
    private bool $finished = false;
    public function __construct(
        private \Laravel\Tracing\Trace $trace,
        private ?string $parent,
        private string $name,
        private int $kind,
    ) {
        $this->id = \bin2hex(SecureRandom\string(8)) as string;
        $this->start = (int)(\microtime(true) * 1000000) * 1000;
    }
    public function child(string $name, int $kind = 1): \Laravel\Tracing\Span {
        return new \Laravel\Tracing\Span($this->trace, $this->id, $name, $kind);
    }
    public function header(): string {
        return '00-'.
            $this->trace->id.
            '-'.
            $this->id.
            ($this->trace->sampled ? '-01' : '-00');
    }
    public function finish(
        \Laravel\Tracing\TraceFields $fields,
        bool $error,
        ?string $name = null,
    ): void {
        if ($this->finished || !$this->trace->sampled) return;
        $this->finished = true;
        $attrs = vec[];
        foreach ($fields as $key => $value)
            $attrs[] = shape(
                'key' => $key,
                'value' => $value is int
                    ? dict['intValue' => (string)$value]
                    : dict['stringValue' => $value],
            );
        $span = dict[
            'traceId' => $this->trace->id,
            'spanId' => $this->id,
            'name' => $name ?? $this->name,
            'kind' => $this->kind,
            'startTimeUnixNano' => (string)$this->start,
            'endTimeUnixNano' =>
                (string)((int)(\microtime(true) * 1000000) * 1000),
            'attributes' => $attrs,
            'status' => shape('code' => $error ? 2 : 0),
        ];
        $parent = $this->parent;
        if ($parent is nonnull) $span['parentSpanId'] = $parent;
        $this->trace->spans[] = $span;
    }
}

final class Telemetry {
    public function __construct(
        private \Illuminate\Log\Logger $logger,
        private \Hacklar\HttpClient $http,
        private string $endpoint,
        private string $service,
        private float $sampleRate,
    ) {}
    public async function handle(
        \Illuminate\Http\Request $request,
        \Hacklar\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $trace = new \Laravel\Tracing\Trace(
            $request->headers['traceparent'] ?? '',
            $this->sampleRate,
        );
        $method = C\contains(
            keyset[
                'GET',
                'POST',
                'PUT',
                'PATCH',
                'DELETE',
                'HEAD',
                'OPTIONS',
                'CONNECT',
                'TRACE',
            ],
            $request->method,
        )
            ? $request->method
            : '_OTHER';
        $span = new \Laravel\Tracing\Span($trace, $trace->parent, $method, 2);
        $request->span = $span;
        $requestId = $request->headers['x-request-id'] ?? '';
        if (!Regex\matches($requestId, re'/^[A-Za-z0-9_.-]{1,96}$/D'))
            $requestId = \bin2hex(SecureRandom\string(16)) as string;
        $log = $this->logger
            ->forContext($request->context)
            ->withContext(dict[
                'request_id' => $requestId,
                'trace_id' => $trace->id,
                'span_id' => $span->id,
            ]);
        $request->logger = $log;
        $start = \microtime(true);
        $status = 500;
        try {
            $response = await $next($request);
            $status = $response->status;
            $response->headers['X-Request-ID'] = $requestId;
            return $response;
        } finally {
            $route = $request->route()?->uri();
            $fields = dict[
                'http.request.method' => $method,
                'http.response.status_code' => $status,
            ];
            if ($route is nonnull) $fields['http.route'] = $route;
            $span->finish(
                $fields,
                $status >= 500,
                $route is null ? $method : $method.' '.$route,
            );
            $fields['duration_ms'] = (int)((\microtime(true) - $start) * 1000);
            $log->log(
                $status >= 500
                    ? \Hacklar\LogLevel::ERROR
                    : \Hacklar\LogLevel::INFO,
                'HTTP request',
                $fields,
            );
            if (!C\is_empty($trace->spans) && $this->endpoint !== '') {
                try {
                    $body = shape(
                        'resourceSpans' => vec[shape(
                            'resource' => shape(
                                'attributes' => vec[shape(
                                    'key' => 'service.name',
                                    'value' =>
                                        shape('stringValue' => $this->service),
                                )],
                            ),
                            'scopeSpans' => vec[shape(
                                'scope' => shape('name' => 'larahack'),
                                'spans' => $trace->spans,
                            )],
                        )],
                    );
                    $reply = await $this->http->request(
                        'POST',
                        $this->endpoint,
                        dict['Content-Type' => 'application/json'],
                        \json_encode($body) as string,
                    );
                    if ($reply['status'] !== 200)
                        $log->log(
                            \Hacklar\LogLevel::WARNING,
                            'Trace export rejected',
                            dict['status' => $reply['status']],
                        );
                } catch (\Exception $_) {
                    $log->log(
                        \Hacklar\LogLevel::WARNING,
                        'Trace export failed',
                    );
                }
            }
        }
    }
}

final class TracedHttpClient
    implements
        \Hacklar\DeadlineHttpClient,
        \Hacklar\StreamingHttpClient,
        \Hacklar\HttpClientTimeout {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private \Laravel\Tracing\Span $parent,
    ) {}

    public function timeoutSeconds(): int {
        $http = $this->http;
        return $http is \Hacklar\HttpClientTimeout
            ? $http->timeoutSeconds()
            : \Hacklar\HttpClientTimeout::DEFAULT_SECONDS;
    }

    public function withDeadline(\Hacklar\HttpDeadline $deadline): this {
        $http = $this->http;
        if (!$http is \Hacklar\DeadlineHttpClient) return $this;
        $next = clone $this;
        $next->http = $http->withDeadline($deadline);
        return $next;
    }

    public async function open(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Hacklar\StreamResponse> {
        $span = $this->parent->child($method, 3);
        $status = 0;
        try {
            $result = await \Hacklar\HttpStreams::open(
                $this->http,
                $method,
                $url,
                self::headers($span, $headers),
                $body,
            );
            $status = $result['status'];
            return $result;
        } finally {
            // An open call finishes at response headers. The caller owns body reads.
            self::finish($span, $method, $status);
        }
    }

    public async function request(
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Hacklar\ClientResponse> {
        $span = $this->parent->child($method, 3);
        $status = 0;
        try {
            $result = await $this->http
                ->request($method, $url, self::headers($span, $headers), $body);
            $status = $result['status'];
            return $result;
        } finally {
            self::finish($span, $method, $status);
        }
    }
    private static function headers(
        \Laravel\Tracing\Span $span,
        dict<string, string> $headers,
    ): dict<string, string> {
        foreach ($headers as $name => $_)
            if (Str\lowercase($name) === 'traceparent') unset($headers[$name]);
        $headers['traceparent'] = $span->header();
        return $headers;
    }
    private static function finish(
        \Laravel\Tracing\Span $span,
        string $method,
        int $status,
    ): void {
        $attrs = dict['http.request.method' => $method];
        if ($status > 0) $attrs['http.response.status_code'] = $status;
        $span->finish($attrs, $status === 0 || $status >= 400);
    }
}
