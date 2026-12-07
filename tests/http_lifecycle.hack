namespace Hacklar\Test;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Illuminate\Contracts\Http\Kernel;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\Terminating;
use type Illuminate\Foundation\Http\Events\RequestHandled;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Pagination\{PaginationState, Paginator};
use type Illuminate\Routing\Router;
use type Hacklar\{
    HttpError,
    HttpLifecycleEvents,
    MiddlewareReference,
    TerminableMiddleware,
};
use type HackCompat\{Handler};

<<__EntryPoint>>
async function http_lifecycle_test(): Awaitable<void> {
    await http_lifecycle_order_contract();
    await terminable_middleware_lifecycle_contract();
    await app_termination_snapshot_contract();
    await overlapping_http_lifecycles_contract();
    await http_pagination_lifetime_contract();
    echo "HTTP lifecycle events and termination callbacks OK\n";
}

async function http_lifecycle_order_contract(): Awaitable<void> {
    $steps = new Ref<vec<string>>(vec[]);
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->get('/failure', async $request ==> {
            $steps->value[] = 'route';
            $request->deferred->push(async () ==> {
                $steps->value[] = 'deferred';
            });
            throw new HttpError(418, 'route failed');
        });
    })
        ->create();
    $request = new Request('GET', '/failure');
    $app->service<HttpLifecycleEvents>()
        ->dispatcher
        ->listen(async $event ==> {
            if ($event is RequestHandled) {
                invariant(
                    $event->request === $request &&
                        $event->response->status === 418 &&
                        \ob_get_contents() === '',
                    'A rendered route failure reaches listeners before the response is sent',
                );
                $event->response->body = 'handled error';
                $steps->value[] = 'handled';
            } else {
                invariant(
                    \ob_get_contents() === 'handled error',
                    'Termination begins after the response has been sent',
                );
                $steps->value[] = 'terminating';
            }
        });
    \ob_start();
    try {
        await $app->terminating(async () ==> {
            $steps->value[] = 'application';
        })
            ->handleRequest($request);
    } finally {
        $body = \ob_get_clean();
    }

    await $request->deferred->run();
    invariant(
        $body === 'handled error' &&
            $steps->value ===
                vec[
                    'route',
                    'handled',
                    'terminating',
                    'deferred',
                    'application',
                ],
        'The handled event, response, termination event and both callback scopes run in order',
    );
}

final class RecordingTerminableMiddleware implements TerminableMiddleware {
    public function __construct(
        private string $name,
        private Ref<vec<string>> $trace,
        private ?string $blockedPath = null,
    ) {}

    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $this->trace->value[] = 'enter '.$this->name;
        if ($request->path === $this->blockedPath)
            return new Response(403, 'blocked');
        return await $next($request);
    }

    public async function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        await \HH\Asio\usleep(10);
        invariant(
            PaginationState::request() === $request,
            'Each terminable middleware inherits its own request context',
        );
        $this->trace->value[] = 'exit '.
            $this->name.
            ':'.
            (string)$response->status.
            ':'.
            (string)Paginator::resolveCurrentPage();
    }
}

async function terminable_middleware_lifecycle_contract(): Awaitable<void> {
    $trace = new Ref<vec<string>>(vec[]);
    $globalGate = new RecordingTerminableMiddleware(
        'global gate',
        $trace,
        '/global-denied',
    );
    $globalEnd = new RecordingTerminableMiddleware('global end', $trace);
    $routeFirst = new RecordingTerminableMiddleware('route first', $trace);
    $routeLast = new RecordingTerminableMiddleware('route last', $trace);
    $excluded = new RecordingTerminableMiddleware('excluded', $trace);
    $replacement = new RecordingTerminableMiddleware('replacement', $trace);
    $routeGate = new RecordingTerminableMiddleware(
        'route gate',
        $trace,
        '/route-denied',
    );
    $routeEnd = new RecordingTerminableMiddleware('route end', $trace);
    $router = new Ref<?Router>(null);
    $first = MiddlewareReference::alias('first');
    $last = MiddlewareReference::alias('last');
    $omit = MiddlewareReference::alias('excluded');

    $app = Application::configure()
        ->withMiddleware($globalGate)
        ->withMiddlewareConfiguration($configuration ==> {
            $configuration->append($globalEnd)
                ->alias(dict[
                    'first' => $routeFirst,
                    'last' => $routeLast,
                    'excluded' => $excluded,
                ])
                ->priority(vec[$first, $last]);
        })
        ->withRouting(($routes, $_services) ==> {
            $router->value = $routes;
            $routes->get('/ready', async $request ==> {
                $trace->value[] = 'action';
                $request->deferred->push(async () ==> {
                    $trace->value[] = 'deferred';
                });
                return new Response(200, 'ready');
            })
                ->middleware(vec[$last, $omit, $first, $routeLast])
                ->withoutMiddleware($omit);
            $routes->get(
                '/route-denied',
                async $_ ==> new Response(200, 'unexpected'),
            )
                ->middleware(vec[$routeGate, $routeEnd]);
            $routes->get(
                '/global-denied',
                async $_ ==> new Response(200, 'unexpected'),
            )
                ->middleware($routeEnd);
            $routes->get(
                '/unresolved',
                async $_ ==> new Response(200, 'unexpected'),
            )
                ->middleware(MiddlewareReference::alias('unknown'));
        })
        ->create()
        ->terminating(async () ==> {
            $trace->value[] = 'application';
        });
    $app->service<HttpLifecycleEvents>()
        ->dispatcher
        ->listen(async $event ==> {
            if ($event is RequestHandled) {
                $trace->value[] = 'handled';
                if ($event->request->path === '/ready') {
                    ($router->value as nonnull)->aliasMiddleware(
                        'last',
                        $replacement,
                    );
                }
            } else {
                $trace->value[] = 'terminating';
            }
        });

    $ready =
        new Request('GET', '/ready', '', dict[], dict[], dict['page' => '3']);
    invariant(
        await capture_kernel_response($app, $ready) === 'ready',
        'The full HTTP lifecycle still sends the response',
    );
    invariant(
        $trace->value ===
            vec[
                'enter global gate',
                'enter global end',
                'enter route first',
                'enter route last',
                'enter route last',
                'action',
                'handled',
                'terminating',
                'exit route first:200:3',
                'exit route last:200:3',
                'exit route last:200:3',
                'exit global gate:200:3',
                'exit global end:200:3',
                'deferred',
                'application',
            ],
        'Termination respects selection and priority, retains handled instances and runs before deferred work',
    );
    invariant(
        PaginationState::request() is null,
        'Termination restores pagination scope',
    );

    $kernel = $app->service<Kernel>();
    foreach (
        dict[
            '/route-denied' => tuple(
                403,
                vec[
                    'enter global gate',
                    'enter global end',
                    'enter route gate',
                ],
                vec[
                    'exit route gate:403:1',
                    'exit route end:403:1',
                    'exit global gate:403:1',
                    'exit global end:403:1',
                ],
            ),
            '/global-denied' => tuple(
                403,
                vec['enter global gate'],
                vec['exit global gate:403:1', 'exit global end:403:1'],
            ),
            '/unresolved' => tuple(
                500,
                vec['enter global gate', 'enter global end'],
                vec['exit global gate:500:1', 'exit global end:500:1'],
            ),
        ] as $path => list($status, $entered, $terminated)
    ) {
        $trace->value = vec[];
        $request = new Request('GET', $path);
        $response = await $kernel->handle($request);
        await $kernel->terminate($request, $response);
        invariant(
            $response->status === $status &&
                $trace->value ===
                    Vec\concat(
                        $entered,
                        vec['handled', 'terminating'],
                        $terminated,
                        vec['application'],
                    ),
            'Termination uses the selected middleware for %s',
            $path,
        );
    }
}

async function app_termination_snapshot_contract(): Awaitable<void> {
    $app = Application::configure()->create();
    $steps = new Ref<vec<string>>(vec[]);
    $registered = new Ref(false);
    await $app->terminating(async () ==> {
        $steps->value[] = 'first';
        if (!$registered->value) {
            $registered->value = true;
            $app->terminating(async () ==> {
                $steps->value[] = 'late';
            });
        }
    })
        ->terminating(async () ==> {
            $steps->value[] = 'second';
        })
        ->terminate();
    invariant(
        $steps->value === vec['first', 'second'],
        'Callbacks registered during termination enter the next snapshot',
    );
    await $app->terminate();
    invariant(
        $steps->value === vec['first', 'second', 'first', 'second', 'late'],
        'Application callbacks persist and retain registration order',
    );
}

async function overlapping_http_lifecycles_contract(): Awaitable<void> {
    $deferred = new Ref<vec<string>>(vec[]);
    $handled = new Ref<dict<string, RequestHandled>>(dict[]);
    $terminationEvents = new Ref(0);
    $appRuns = new Ref(0);
    $middlewareTrace = new Ref<vec<string>>(vec[]);
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $handle = async (Request $request) ==> {
            if ($request->path === '/slow') await \HH\Asio\usleep(3000);
            $request->deferred->push(async () ==> {
                $deferred->value[] = $request->path;
            });
            return new Response(200, $request->path);
        };
        foreach (vec['slow', 'fast'] as $name) {
            $router->get('/'.$name, $handle)
                ->middleware(
                    new RecordingTerminableMiddleware($name, $middlewareTrace),
                );
        }
    })
        ->create();
    $app->service<HttpLifecycleEvents>()
        ->dispatcher
        ->listen(async $event ==> {
            if ($event is RequestHandled) {
                invariant(
                    PaginationState::request() === $event->request,
                    'The handled event inherits the request of its own kernel invocation',
                );
                $handled->value[$event->request->path] = $event;
            }
            if ($event is Terminating) $terminationEvents->value++;
        });
    $app = $app->terminating(async () ==> {
        await \HH\Asio\usleep(1000);
        $appRuns->value++;
    });

    $kernel = $app->service<Kernel>();
    $requests = vec[
        new Request('GET', '/slow', '', dict[], dict[], dict['page' => '8']),
        new Request('GET', '/fast', '', dict[], dict[], dict['page' => '4']),
    ];
    $responses =
        await Vec\map_async($requests, $request ==> $kernel->handle($request));
    invariant(
        C\is_empty($deferred->value),
        'Handling leaves deferred work pending',
    );
    foreach ($requests as $index => $request) {
        $event = ($handled->value[$request->path] ?? null) as nonnull;
        invariant(
            $event->request === $request &&
                $event->response === $responses[$index],
            'Each event retains the request and response for its own lifecycle',
        );
    }
    await Vec\map_with_key_async(
        $requests,
        ($index, $request) ==> $kernel->terminate($request, $responses[$index]),
    );
    invariant(
        Vec\sort($deferred->value) === vec['/fast', '/slow'] &&
            $terminationEvents->value === 2 &&
            $appRuns->value === 2 &&
            Vec\sort($middlewareTrace->value) ===
                vec[
                    'enter fast',
                    'enter slow',
                    'exit fast:200:4',
                    'exit slow:200:8',
                ],
        'Both requests drain their own work and run application callbacks once',
    );
}

async function http_pagination_lifetime_contract(): Awaitable<void> {
    $deferredPage = new Ref<int>(0);
    $terminationPage = new Ref<int>(0);
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->get('/stream', async $request ==> {
            $request->deferred->push(async () ==> {
                $deferredPage->value = Paginator::resolveCurrentPage();
            });
            return Response::stream(
                'text/plain',
                () ==> vec[
                    (string)Paginator::resolveCurrentPage(),
                ],
            );
        });
    })
        ->create()
        ->terminating(async () ==> {
            $terminationPage->value = Paginator::resolveCurrentPage();
        });
    $request =
        new Request('GET', '/stream', '', dict[], dict[], dict['page' => '7']);

    \ob_start();
    try {
        await $app->handleRequest($request);
    } finally {
        $body = \ob_get_clean();
    }

    invariant(
        $body === '7' &&
            $deferredPage->value === 7 &&
            $terminationPage->value === 7 &&
            PaginationState::request() is null,
        'Streaming and termination share the request pagination context until the request ends',
    );
}
