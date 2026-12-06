namespace Lara\Test;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Illuminate\Contracts\Http\Kernel;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\Terminating;
use type Illuminate\Foundation\Http\Events\RequestHandled;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Pagination\{PaginationState, Paginator};
use type Lara\{HttpError, HttpLifecycleEvents};

<<__EntryPoint>>
async function http_lifecycle_test(): Awaitable<void> {
    await http_lifecycle_order_contract();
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
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->get('/{name}', async $request ==> {
            if ($request->path === '/slow') await \HH\Asio\usleep(3000);
            $request->deferred->push(async () ==> {
                $deferred->value[] = $request->path;
            });
            return new Response(200, $request->path);
        });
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
    $requests = vec[new Request('GET', '/slow'), new Request('GET', '/fast')];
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
            $appRuns->value === 2,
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
