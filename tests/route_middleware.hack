namespace Hacklar\Test;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Illuminate\Auth\TokenGuard;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Hacklar\{Method, MiddlewareReference};
use type HackCompat\{Middleware};

function tracing_route_middleware(
    Ref<vec<string>> $trace,
    string $name,
): Middleware {
    return async (Request $request, \HackCompat\Handler $next) ==> {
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

async function excluded_route_middleware(): Awaitable<void> {
    $trace = new Ref(vec[]);
    $global = tracing_route_middleware($trace, 'global');
    $original = tracing_route_middleware($trace, 'original');
    $replacement = tracing_route_middleware($trace, 'replacement');
    $direct = tracing_route_middleware($trace, 'direct');
    $grouped = tracing_route_middleware($trace, 'shared');
    $sameBehavior = tracing_route_middleware($trace, 'shared');
    $tail = tracing_route_middleware($trace, 'tail');
    $alias = MiddlewareReference::alias('late');
    $group = MiddlewareReference::group('removed');

    $auth =
        new TokenGuard(async $token ==> $token === 'valid' ? 'operator' : null);
    $app = Application::configure()
        ->withMiddleware($global)
        ->withRouting(($router, $_services) ==> {
            $router->aliasMiddleware('late', $original)
                ->aliasMiddleware('same-handler', $replacement)
                ->middlewareGroup('leaf', vec[$grouped])
                ->middlewareGroup(
                    'removed',
                    vec[MiddlewareReference::group('leaf')],
                );
            $router->group(
                '/api',
                '',
                vec[$group, $sameBehavior],
                $routes ==> {
                    $route = $routes->get('/allowed', async $request ==> {
                        $trace->value[] = 'handler';
                        $bound = $request->route() as nonnull;
                        invariant(
                            $bound->excludedMiddleware() ===
                                vec[$direct, $alias, $group, $global],
                            'The bound route retains ordered exclusion declarations',
                        );
                        return new Response(200, '');
                    })
                        ->middleware(vec[
                            $direct,
                            $global,
                            $original,
                            $alias,
                            $grouped,
                            MiddlewareReference::alias('same-handler'),
                            $tail,
                            $tail,
                        ])
                        ->withoutMiddleware($direct)
                        ->withoutMiddleware(vec[$alias, $group, $global]);
                    invariant(
                        C\count($route->gatherMiddleware()) === 10,
                        'Exclusions leave the original list of selected middleware intact',
                    );
                },
            );
            $router->get('/guarded', async $request ==> {
                $trace->value[] = 'guarded';
                return new Response(200, $request->principal ?? '');
            })
                ->middleware(vec[
                    $alias,
                    (Request $request, \HackCompat\Handler $next) ==>
                        $auth->handle($request, $next),
                ])
                ->withoutMiddleware($alias);

            $router->aliasMiddleware('late', $replacement);
            invariant(
                $router->resolveMiddleware(
                    vec[
                        unselected_middleware<>,
                        $tail,
                    ],
                    vec[unselected_middleware<>],
                ) ===
                    vec[$tail],
                'A named function pointer is excluded by its exact identity',
            );
        })
        ->create();

    $allowed = await $app->handle(new Request('GET', '/api/allowed'));
    invariant(
        $allowed->status === 200 &&
            $trace->value ===
                vec[
                    'before global',
                    'before shared',
                    'before original',
                    'before tail',
                    'before tail',
                    'handler',
                    'after tail',
                    'after tail',
                    'after original',
                    'after shared',
                    'after global',
                ],
        'Exclusions match resolved identities and leave unrelated order and repetitions',
    );

    $trace->value = vec[];
    $denied = await $app->handle(new Request('GET', '/guarded'));
    invariant(
        $denied->status === 401 &&
            ($denied->headers['WWW-Authenticate'] ?? '') === 'Bearer' &&
            $trace->value === vec['before global', 'after global'],
        'An unrelated authentication middleware still denies the request',
    );
    $trace->value = vec[];
    $allowed = await $app->handle(new Request(
        'GET',
        '/guarded',
        '',
        dict['Authorization' => 'Bearer valid'],
    ));
    invariant(
        $allowed->status === 200 &&
            $allowed->body === 'operator' &&
            $trace->value === vec['before global', 'guarded', 'after global'],
        'An authenticated request still reaches the selected route',
    );
}

async function unselected_middleware(
    Request $request,
    \HackCompat\Handler $next,
): Awaitable<Response> {
    return await $next($request);
}

async function prioritized_route_middleware(): Awaitable<void> {
    $trace = new Ref(vec[]);
    $start = tracing_route_middleware($trace, 'start');
    $unranked = tracing_route_middleware($trace, 'unranked');
    $before = tracing_route_middleware($trace, 'before');
    $original = tracing_route_middleware($trace, 'original');
    $work = tracing_route_middleware($trace, 'work');
    $between = tracing_route_middleware($trace, 'between');
    $after = tracing_route_middleware($trace, 'after');
    $fallback = tracing_route_middleware($trace, 'fallback');
    $excluded = tracing_route_middleware($trace, 'excluded');
    $alias = MiddlewareReference::alias('auth');
    $guard =
        new TokenGuard(async $token ==> $token === 'valid' ? 'operator' : null);
    $authTrace = tracing_route_middleware($trace, 'auth');
    $authenticate = (Request $request, \HackCompat\Handler $next) ==>
        $authTrace(
            $request,
            (Request $inner) ==> $guard->handle($inner, $next),
        );

    $app = Application::configure()
        ->withMiddlewareConfiguration($middleware ==> {
            $middleware->alias(dict['auth' => $original])
                ->priority(vec[$alias, $work, $excluded])
                ->appendToPriorityList(vec[$alias, $work], $after)
                ->appendToPriorityList($unranked, $fallback)
                ->prependToPriorityList(
                    MiddlewareReference::alias('discarded-anchor'),
                    $before,
                )
                ->prependToPriorityList(vec[$work, $alias], $before)
                ->prependToPriorityList($after, $between)
                ->prependToPriorityList($alias, $work);
        })
        ->withRouting(($router, $_services) ==> {
            $route = $router->get('/priority', async $request ==> {
                $trace->value[] = 'handler';
                return new Response(200, $request->principal ?? '');
            })
                ->middleware(vec[
                    $start,
                    $fallback,
                    $unranked,
                    $after,
                    $alias,
                    $original,
                    $work,
                    $between,
                    $before,
                    $work,
                    $excluded,
                ])
                ->withoutMiddleware($excluded);
            invariant(
                $router->gatherRouteMiddleware($route) ===
                    vec[
                        $start,
                        $before,
                        $original,
                        $original,
                        $work,
                        $work,
                        $between,
                        $after,
                        $fallback,
                        $unranked,
                    ],
                'Relative priorities use the nearest list boundaries and preserve repeats',
            );
            $router->aliasMiddleware('auth', $authenticate);
            invariant(
                $router->gatherRouteMiddleware($route) ===
                    vec[
                        $start,
                        $before,
                        $authenticate,
                        $work,
                        $work,
                        $between,
                        $after,
                        $fallback,
                        $unranked,
                        $original,
                    ],
                'The priority rank follows the rebound alias and keeps exact identity',
            );
        })
        ->create();

    $denied = await $app->handle(new Request('GET', '/priority'));
    invariant(
        $denied->status === 401 &&
            $trace->value ===
                vec[
                    'before start',
                    'before before',
                    'before auth',
                    'after auth',
                    'after before',
                    'after start',
                ],
        'Authentication runs in priority order and stops the protected middleware',
    );
    $trace->value = vec[];
    $allowed = await $app->handle(new Request(
        'GET',
        '/priority',
        '',
        dict['Authorization' => 'Bearer valid'],
    ));
    $expected = vec[
        'start',
        'before',
        'auth',
        'work',
        'work',
        'between',
        'after',
        'fallback',
        'unranked',
        'original',
    ];
    invariant(
        $allowed->status === 200 &&
            $allowed->body === 'operator' &&
            $trace->value ===
                Vec\concat(
                    Vec\map($expected, $name ==> 'before '.$name),
                    vec['handler'],
                    Vec\map(Vec\reverse($expected), $name ==> 'after '.$name),
                ),
        'Dispatch runs the same prioritized sequence and unwinds it in reverse',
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
        $handler = async (Request $_) ==> {
            $trace->value[] = 'handler';
            return new Response(200, '');
        };
        $inline = tracing_route_middleware($trace, 'inline');
        $router->get($path, $handler)->middleware(vec[$inline, $entry]);
        $router->get('/without'.$path, $handler)
            ->middleware($inline)
            ->withoutMiddleware($entry);
    }

    foreach (vec['', '/without'] as $prefix) {
        try {
            await $router->dispatch(new Request('GET', $prefix.'/alias'));
            invariant_violation('An unknown middleware alias must fail');
        } catch (\InvalidArgumentException $error) {
            invariant(
                $error->getMessage() === 'Unknown middleware alias [parent].',
                'The selector distinguishes aliases from groups',
            );
        }
        try {
            await $router->dispatch(new Request('GET', $prefix.'/group'));
            invariant_violation('An unknown middleware group must fail');
        } catch (\InvalidArgumentException $error) {
            invariant(
                $error->getMessage() === 'Unknown middleware group [missing].',
                'Resolution reports the unknown typed group',
            );
        }
        try {
            await $router->dispatch(new Request('GET', $prefix.'/cycle'));
            invariant_violation('Indirect cycles must fail');
        } catch (\LogicException $error) {
            invariant(
                $error->getMessage() === 'Circular middleware group [parent].',
                'The resolver detects cycles across nested groups',
            );
        }
    }
    invariant(
        $trace->value === vec[],
        'A route with unresolved middleware starts no route middleware or action',
    );
    $router->middlewareGroup('child', vec[]);
    foreach (vec['/cycle', '/without/cycle'] as $path) {
        $trace->value = vec[];
        $recovered = await $router->dispatch(new Request('GET', $path));
        invariant(
            $recovered->status === 200 &&
                $trace->value ===
                    vec['before inline', 'handler', 'after inline'],
            'Replacing a cyclic group recovers both original route stacks',
        );
    }
}

<<__EntryPoint>>
async function test_route_middleware_names(): Awaitable<void> {
    await configured_route_middleware();
    await excluded_route_middleware();
    await prioritized_route_middleware();
    await invalid_route_middleware();
    echo
        "Typed route middleware aliases, groups, exclusions and priority passed\n";
}
