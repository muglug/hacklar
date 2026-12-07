namespace Laravel\Tracing;

use namespace HH\Lib\Str;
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
