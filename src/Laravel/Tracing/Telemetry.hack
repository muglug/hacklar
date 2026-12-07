namespace Laravel\Tracing;

use namespace HH\Lib\{C, Regex, SecureRandom};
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
        \HackCompat\Handler $next,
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
