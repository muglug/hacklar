namespace Hacklar\Test;

use namespace HH\Lib\{C, IO, OS, Vec};
use type HH\Lib\Ref;
use type Hacklar\OwnedHttpBody;
use type Illuminate\Http\Client\{
    ClientRequestHandler,
    Factory,
    Request,
    Response,
};
use type Hacklar\Testing\FakeHttpClient;

<<__EntryPoint>>
async function http_client_middleware_tests(): Awaitable<void> {
    $log = new Ref<vec<string>>(vec[]);
    $http = (new Factory())->preventStrayRequests();
    $http->globalMiddleware(async (
        Request $request,
        ClientRequestHandler $next,
    ) ==> {
        $log->value[] = 'outer before';
        $response = await $next($request);
        $log->value[] = 'outer after';
        return $response;
    })
        ->globalRequestMiddleware($request ==> {
            $log->value[] = 'global request';
            return $request->withHeader('X-Global', 'on');
        })
        ->globalResponseMiddleware($response ==> {
            $log->value[] = 'global response';
            invariant(
                $response->header('x-local') === 'first',
                'Response middleware unwinds in reverse order',
            );
            return $response->withHeader(
                'x-global-response',
                vec['ready', 'verified'],
            );
        })
        ->fake(dict[
            'https://bridge.test/retry' => async (Request $request) ==> {
                $log->value[] = 'transport';
                invariant(
                    $request->hasHeader('X-Global', 'on') &&
                        $request->hasHeader('X-Local', 'on') &&
                        !$request->hasHeader('X-Remove') &&
                        !$request->hasHeader('Content-Length') &&
                        $request->body() === 'edited',
                    'Outgoing header and body middleware runs before a fake is invoked',
                );
                $attempt = C\count($log->value);
                return
                    Factory::response('from fake', $attempt === 4 ? 503 : 201);
            },
        ]);
    $pending = $http->withRequestMiddleware($request ==> {
        $log->value[] = 'local request';
        return $request
            ->withHeader('X-Local', 'on')
            ->withoutHeader('X-Remove')
            ->withBody('edited');
    })
        ->withResponseMiddleware($response ==> {
            $log->value[] = 'local response';
            return $response->withHeader('X-Local', 'first');
        })
        ->withHeaders(dict['X-Remove' => 'true', 'Content-Length' => '9'])
        ->retry(2);
    $reply = await $pending->post(
        'https://bridge.test/retry',
        dict['input' => 'original'],
    );
    $cycle = vec[
        'outer before',
        'global request',
        'local request',
        'transport',
        'local response',
        'global response',
        'outer after',
    ];
    invariant(
        $reply->status() === 201 &&
            $reply->body() === 'from fake' &&
            $reply->header('X-GLOBAL-RESPONSE') === 'ready, verified' &&
            $log->value === Vec\concat($cycle, $cycle),
        'Every retry uses the same ordered request and response middleware',
    );
    $http->assertSentInOrder(vec[
        (Request $request, ?Response $response) ==>
            $request->body() === 'edited' &&
            $response?->status() === 503 &&
            $response?->header('x-global-response') === '',
        (Request $request, ?Response $response) ==>
            $request->hasHeader('X-Local', 'on') &&
            $response?->status() === 201,
    ]);

    $short = (new Factory())->preventStrayRequests()->record();
    $synthetic = await $short->withMiddleware(
        async (Request $_request, ClientRequestHandler $_next) ==>
            Factory::response('cached', 203),
    )
        ->get('https://bridge.test/short');
    invariant(
        $synthetic->status() === 203 && $synthetic->body() === 'cached',
        'Middleware can satisfy a request without dispatch',
    );
    $short->assertNothingSent();

    $group = (new Factory())->globalRequestMiddleware(
        $request ==> $request->withHeader('X-Global', 'pool'),
    )
        ->fake();
    $pooled = await $group->pool($pool ==> {
        $pool->as('check')
            ->using($pending ==> {
                $pending->withResponseMiddleware(
                    $response ==> $response->withHeader('X-Local', 'pool'),
                );
            })
            ->get('https://bridge.test/pooled');
    });
    $pooledResponse = $pooled['check'] ?? null;
    invariant(
        $pooledResponse is Response &&
            $pooledResponse->header('X-Local') === 'pool',
        'Pool entries can add their own middleware',
    );
    $group->assertSent(
        ($request, $_reply) ==> $request->hasHeader('X-Global', 'pool'),
    );

    $rewritten = (new Factory())->fake(dict[
        'https://rewritten.test/after' => Factory::response(
            'unavailable',
            503,
            dict['Set-Cookie' => 'place=actual; Path=/'],
        ),
    ]);
    $changed = await $rewritten->withRequestMiddleware(
        $_request ==>
            new Request('POST', 'https://rewritten.test/after', dict[], null),
    )
        ->withCookies(dict[], 'bridge.test')
        ->retry(
            2,
            0,
            ($_error, $_pending, $method) ==> $method === 'GET',
            false,
        )
        ->get('https://bridge.test/before');
    invariant(
        $changed->status() === 503 &&
            $changed->cookies()->headerFor('https://rewritten.test/after') ===
                'place=actual' &&
            $changed->cookies()->headerFor('https://bridge.test/') is null,
        'Retry policy sees the wire method and host-only cookies use the dispatched URL',
    );
    $rewritten->assertSentCount(1);

    $handles = new Ref<vec<IO\MemoryHandle>>(vec[]);
    $wire = new FakeHttpClient(
        $_request ==> shape('status' => 200, 'body' => 'buffer'),
        $_request ==> {
            $handle = new IO\MemoryHandle('live bytes');
            $handles->value[] = $handle;
            return shape(
                'status' => 200,
                'headers' => dict['X-Native' => vec['yes']],
                'body' => $handle,
            );
        },
    );
    $live = (new Factory($wire))->record();
    $stream = await $live->withResponseMiddleware($response ==> {
        invariant(
            $response->streamHandle() is nonnull,
            'Response middleware can inspect an undrained native stream',
        );
        return $response->withHeader('X-Native', 'mapped');
    })
        ->open('GET', 'https://bridge.test/live');
    try {
        invariant(
            ($stream['headers']['X-Native'] ?? null) === vec['mapped'],
            'Native response headers can be mapped',
        );
        $body = await $stream['body']->readAllAsync();
        invariant(
            $body === 'live bytes',
            'Mapping headers leaves the native body readable',
        );
    } finally {
        $stream['body']->close();
    }
    $closed = Factory::response('closed')->close();
    invariant($closed->body() === 'closed', 'Closing a buffered response');
    $proxied = await $live->withResponseMiddleware($response ==> {
        $body = $response->streamHandle();
        invariant($body is nonnull, 'Expected a transport body');
        return $response->withStream(new OwnedHttpBody($body));
    })
        ->open('GET', 'https://bridge.test/proxied');
    try {
        $body = await $proxied['body']->readAllAsync();
        invariant(
            $body === 'live bytes',
            'A response stream can wrap the transport body',
        );
    } finally {
        $proxied['body']->close();
    }
    $replaced = await $live->withResponseMiddleware(
        $_response ==> Factory::response('replacement', 202),
    )
        ->open('GET', 'https://bridge.test/replaced');
    try {
        $body = await $replaced['body']->readAllAsync();
        invariant(
            $replaced['status'] === 202 && $body === 'replacement',
            'Stream middleware can replace a response',
        );
    } finally {
        $replaced['body']->close();
    }
    $throwing = $live->withResponseMiddleware($_response ==> {
        throw new \InvalidArgumentException('Mapper failed');
    });
    try {
        await $throwing->open('GET', 'https://bridge.test/throw');
        invariant_violation('The response mapper should throw');
    } catch (\InvalidArgumentException $error) {
        invariant(
            $error->getMessage() === 'Mapper failed',
            'The mapping error is preserved',
        );
    }
    $fakes = (new Factory())->fake(async (Request $request) ==> {
        $handle = new IO\MemoryHandle('faked stream');
        $handles->value[] = $handle;
        return Response::fromStream(
            shape(
                'status' => 201,
                'headers' => dict[],
                'body' => $handle,
            ),
            $request->url(),
        );
    });
    $buffered = await $fakes->get('https://bridge.test/fake');
    invariant(
        $buffered->body() === 'faked stream',
        'Buffered sends can consume a streaming fake',
    );
    $native = await $fakes->createPendingRequest()
        ->open('GET', 'https://bridge.test/fake');
    try {
        $bytes = await $native['body']->readAllAsync();
        invariant(
            $bytes === 'faked stream',
            'A fake can supply a native stream',
        );
    } finally {
        $native['body']->close();
    }
    invariant(
        C\count($handles->value) === 6,
        'Each streamed request opened a handle',
    );
    foreach ($handles->value as $handle) {
        try {
            await $handle->readAllAsync();
            invariant_violation('Released streams must be closed');
        } catch (OS\ErrnoException $error) {
            invariant(
                $error->getErrno() === OS\Errno::EBADF,
                'The released handle has closed',
            );
        }
    }
}
