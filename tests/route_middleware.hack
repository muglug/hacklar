namespace Lara\Test;

use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Lara\{Method, Middleware, MiddlewareReference};

function tracing_route_middleware(
    Ref<vec<string>> $trace,
    string $name,
): Middleware {
    return async (Request $request, \Lara\Handler $next) ==> {
        $trace->value[] = 'before '.$name;
        $response = await $next($request);
        $trace->value[] = 'after '.$name;
        return $response;
    };
}

async function configured_route_middleware(): Awaitable<void> {
    $trace = new Ref(vec[]);
    $app = Application::configure()
        ->withMiddlewareConfiguration($middleware ==> {
            $middleware
                ->append(tracing_route_middleware($trace, 'global'))
                ->alias(dict[
                    'outer' => tracing_route_middleware($trace, 'outer'),
                    'shared' => tracing_route_middleware($trace, 'original'),
                ])
                ->group('nested', vec[
                    tracing_route_middleware($trace, 'inline'),
                    MiddlewareReference::alias('shared'),
                ])
                ->group('stack', vec[
                    MiddlewareReference::alias('outer'),
                    MiddlewareReference::group('nested'),
                ]);
        })
        ->withRouting(($router, $_services) ==> {
            $router->middlewareGroup('shared', vec[
                tracing_route_middleware($trace, 'group'),
            ]);
            $router->group(
                '/api',
                'api.',
                vec[
                    MiddlewareReference::group('stack'),
                ],
                $routes ==> {
                    $route = $routes
                        ->named(
                            Method::GET,
                            'profile',
                            '/profile',
                            async $request ==> {
                                $trace->value[] = 'handler';
                                return new Response(
                                    200,
                                    $request->route()?->getName() ?? '',
                                );
                            },
                            vec[tracing_route_middleware($trace, 'named')],
                        )
                        ->middleware(MiddlewareReference::alias('shared'))
                        ->middleware(vec[MiddlewareReference::group('shared')]);
                    invariant(
                        C\count($route->gatherMiddleware()) === 4,
                        'A route retains its ordered middleware declarations',
                    );
                },
            );

            $router->aliasMiddleware(
                'shared',
                tracing_route_middleware($trace, 'updated'),
            );
            invariant(
                $router->hasMiddlewareGroup('stack') &&
                    !$router->hasMiddlewareGroup('missing') &&
                    C\contains_key($router->getMiddleware(), 'shared'),
                'The configuration and direct registration share one router registry',
            );
            $router->get('/outside', async $_ ==> {
                $trace->value[] = 'outside';
                return new Response(200, '');
            });
        })
        ->create();

    $response = await $app->handle(new Request('GET', '/api/profile'));
    invariant(
        $response->status === 200 &&
            $response->body === 'api.profile' &&
            $trace->value ===
                vec[
                    'before global',
                    'before outer',
                    'before inline',
                    'before updated',
                    'before named',
                    'before updated',
                    'before group',
                    'handler',
                    'after group',
                    'after updated',
                    'after named',
                    'after updated',
                    'after inline',
                    'after outer',
                    'after global',
                ],
        'Aliases and nested groups expand in route order and keep callable repetition',
    );
    $trace->value = vec[];
    $outside = await $app->handle(new Request('GET', '/outside'));
    invariant(
        $outside->status === 200 &&
            $trace->value === vec['before global', 'outside', 'after global'],
        'Route groups leave later routes untouched',
    );
}

async function invalid_route_middleware(): Awaitable<void> {
    $router = new Router();
    $trace = new Ref(vec[]);
    $router
        ->middlewareGroup('parent', vec[MiddlewareReference::group('child')])
        ->middlewareGroup('child', vec[MiddlewareReference::group('parent')]);
    foreach (
        dict[
            '/alias' => MiddlewareReference::alias('parent'),
            '/group' => MiddlewareReference::group('missing'),
            '/cycle' => MiddlewareReference::group('parent'),
        ] as $path => $entry
    ) {
        $router
            ->get($path, async $_ ==> {
                $trace->value[] = 'handler';
                return new Response(200, '');
            })
            ->middleware(
                vec[tracing_route_middleware($trace, 'inline'), $entry],
            );
    }
    try {
        await $router->dispatch(new Request('GET', '/alias'));
        invariant_violation('An unknown middleware alias must fail');
    } catch (\InvalidArgumentException $error) {
        invariant(
            $error->getMessage() === 'Unknown middleware alias [parent].',
            'The selector distinguishes aliases from groups',
        );
    }
    try {
        await $router->dispatch(new Request('GET', '/group'));
        invariant_violation('An unknown middleware group must fail');
    } catch (\InvalidArgumentException $error) {
        invariant(
            $error->getMessage() === 'Unknown middleware group [missing].',
            'Resolution reports the unknown typed group',
        );
    }
    try {
        await $router->dispatch(new Request('GET', '/cycle'));
        invariant_violation('Indirect cycles must fail');
    } catch (\LogicException $error) {
        invariant(
            $error->getMessage() === 'Circular middleware group [parent].',
            'The resolver detects cycles across nested groups',
        );
    }
    invariant(
        $trace->value === vec[],
        'A route with unresolved middleware starts no route middleware or action',
    );
    $router->middlewareGroup('child', vec[]);
    $recovered = await $router->dispatch(new Request('GET', '/cycle'));
    invariant(
        $recovered->status === 200 &&
            $trace->value === vec['before inline', 'handler', 'after inline'],
        'Replacing a cyclic group fixes routes that reference its name',
    );
}

<<__EntryPoint>>
async function test_route_middleware_names(): Awaitable<void> {
    await configured_route_middleware();
    await invalid_route_middleware();
    echo "Typed route middleware aliases and groups passed\n";
}
