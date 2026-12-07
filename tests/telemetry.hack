namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
use namespace Hacklar;

<<__EntryPoint>>
async function telemetry_tests(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        $lines = new \HH\Lib\Ref<vec<string>>(vec[]);
        $logger = new \Illuminate\Log\Logger(Hacklar\LogLevel::INFO, $line ==> {
            $lines->value[] = $line;
        });
        $capture = new Hacklar\Testing\FakeHttpClient(
            $_ ==> shape('status' => 200, 'body' => '{}'),
        );
        $endpoint = \App\setting('TEST_TRACE_ENDPOINT', '');
        $export = $endpoint === '' ? $capture : new Hacklar\CurlClient();
        $telemetry = new \Laravel\Tracing\Telemetry(
            $logger,
            $export,
            $endpoint === '' ? 'http://collector.test/v1/traces' : $endpoint,
            'larahack-integration',
            1.0,
        );
        $app = \Illuminate\Foundation\Application::configure()
            ->withTelemetry($telemetry)
            ->withRouting(($routes, $_) ==> {
                $routes->get('/items/{id}', async $r ==> {
                    $logger = $r->logger as nonnull;
                    $logger->log(Hacklar\LogLevel::DEBUG, 'filtered');
                    $logger->log(Hacklar\LogLevel::INFO, 'Item viewed');
                    $span = ($r->span as nonnull)->child('render item');
                    try {
                        $sql =
                            \Laravel\Tracing\TracedExecutor::wrap($db, $span);
                        await $sql->execute(
                            Hacklar\Sql::raw('SELECT 1 AS test_value'),
                        );
                        $response = await (
                            new \Laravel\Tracing\TracedHttpClient(
                                $capture,
                                $span,
                            )
                        )->request('GET', 'https://example.org', dict[], null);
                        return new \Illuminate\Http\Response(
                            '',
                            $response['status'],
                        );
                    } finally {
                        $span->finish(dict[], false);
                    }
                });
            })
            ->create();
        $trace = '0123456789abcdef0123456789abcdef';
        $parent = 'abcdef0123456789';
        $headers = dict[
            'traceparent' => '00-'.$trace.'-'.$parent.'-01',
            'x-request-id' => 'request-42',
        ];
        $reply = await $app->handle(
            new \Illuminate\Http\Request(
                'GET',
                '/items/private-value',
                '',
                $headers,
            ),
        );
        invariant(
            ($reply->headers['X-Request-ID'] ?? null) === 'request-42',
            'Request ID response',
        );
        invariant(
            C\count($lines->value) === 2 &&
                Str\contains($lines->value[0], $trace) &&
                !Str\contains($lines->value[1], 'private-value'),
            'Correlated request logs and severity filter',
        );
        $sent = $capture->sent();
        invariant(
            Str\starts_with(
                $sent[0]['headers']['traceparent'] ?? '',
                '00-'.$trace.'-',
            ),
            'Propagated outbound context',
        );
        if ($endpoint === '') {
            $body = $sent[1]['body'] as string;
            invariant(
                Str\contains($body, $parent) &&
                    Str\contains($body, 'render item') &&
                    !Str\contains($body, 'private-value'),
                'Export has parent and application span',
            );
        }
        $headers['traceparent'] = '00-'.$trace.'-'.$parent.'-00';
        await $app->handle(
            new \Illuminate\Http\Request('GET', '/items/2', '', $headers),
        );
        invariant(
            C\count($capture->sent()) === C\count($sent) + 1,
            'Unsampled parent propagates without export',
        );
        echo "Request logging and distributed tracing passed\n";
    } finally {
        await $db->close();
    }
}
