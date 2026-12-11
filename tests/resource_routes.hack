namespace Hacklar\Test;

use namespace HH\Lib\{C, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Queue\WorkerStopReason;
use type Illuminate\Routing\{PendingResourceRegistration, RouteAction, Router};
use type Illuminate\Routing\Controllers\{
    ControllerMiddlewareDefinition,
    HasMiddleware,
    Middleware as ControllerMiddleware,
};
use type Hacklar\{
    ControllerActions,
    InvokableController,
    Method,
    MiddlewareReference,
    ResourceAction,
    ResourceController,
    RouteModelBinding,
    RouteRows,
};
use type HackCompat\{Middleware};

final class ResourceControllerRecord {
    public function __construct(public string $handle) {}
}

final class ResourceRoutesController implements HasMiddleware {
    public static int $middlewareCalls = 0;

    public function __construct(private int $instance) {}

    public static function middleware(): vec<ControllerMiddlewareDefinition> {
        self::$middlewareCalls++;
        return vec[
            MiddlewareReference::alias('static-shared'),
            (
                new ControllerMiddleware(
                    MiddlewareReference::group('static-members'),
                )
            )->only(vec['show', 'update'])
                ->except('update'),
            new ControllerMiddleware(
                vec[singleton_stack_marker('W')],
                vec['update'],
                vec['show'],
            ),
            (new ControllerMiddleware(singleton_stack_marker('X')))->only(
                vec[],
            ),
        ];
    }

    public function index(): Response {
        return new Response('list:'.$this->instance, 200);
    }

    public function show(ResourceControllerRecord $record): Response {
        return new Response($record->handle.':'.$this->instance, 200);
    }

    public function update(Request $request): Response {
        return new Response($request->method.':'.$this->instance, 200);
    }
}

async function controller_resource_routes(): Awaitable<void> {
    $made = new Ref<int>(0);
    $app = Application::configure()
        ->withServices($services ==> {
            $services->bind<ResourceRoutesController>($_ ==> {
                $made->value++;
                return new ResourceRoutesController($made->value);
            });
        })
        ->withRouting(($router, $services) ==> {
            $actionMiddleware = MiddlewareReference::alias('resource-controller');
            $controller = ResourceController::forType<ResourceRoutesController>(
                $services,
                dict[
                    ResourceAction::INDEX => async (ResourceRoutesController $action, Request $_request) ==>
                        $action->index(),
                    ResourceAction::SHOW => async (ResourceRoutesController $action, Request $request) ==>
                        $action->show(
                            ($request->route() as nonnull)->parameter('item') as ResourceControllerRecord,
                        ),
                    ResourceAction::UPDATE => async (ResourceRoutesController $action, Request $request) ==>
                        $action->update($request),
                ],
                dict[
                    ResourceAction::SHOW => vec[$actionMiddleware],
                    ResourceAction::UPDATE => vec[$actionMiddleware],
                ],
            );
            $router->group(
                shape('prefix' => '/controllers', 'as' => 'controllers.', 'middleware' => vec[singleton_stack_marker('G')]),
                $group ==> {
                    $routes = $group->pendingApiResource('records', null, $controller)
                        ->only(vec['index', 'show', 'update'])
                        ->parameter('records', 'item')
                        ->name('show', 'read')
                        ->scoped(dict['item' => 'handle'])
                        ->bindModels(dict[
                            'item' => RouteModelBinding::forModel<ResourceControllerRecord>(
                                async (string $key, ?string $field) ==> {
                                    invariant($field === 'handle', 'Controller model key');
                                    return $key === 'sample'
                                        ? new ResourceControllerRecord($key)
                                        : null;
                                },
                            ),
                        ])
                        ->missing(async ($_request, $_error) ==> new Response('missing', 410))
                        ->middleware(async (Request $request, \HackCompat\Handler $next) ==> {
                            if ($request->header('X-Deny') === 'yes')
                                return new Response('denied', 403);
                            $response = await $next($request);
                            $response->headers['X-Singleton-Stack'] =
                                'R'.($response->headers['X-Singleton-Stack'] ?? '');
                            return $response;
                        })
                        ->withoutMiddlewareFor('update', $actionMiddleware)
                        ->register();
                    $show = $routes[1];
                    invariant(
                        $show->getName() === 'controllers.read' &&
                            $show->getControllerClass() === nameof ResourceRoutesController &&
                            $show->getActionName() === nameof ResourceRoutesController.'@show' &&
                            $show->getActionMethod() === 'show' &&
                            $group->url('controllers.read', dict['item' => 'sample']) === '/controllers/records/sample',
                        'Resource controller metadata preserves route and method inference',
                    );
                },
            );
            $router->aliasMiddleware('resource-controller', singleton_stack_marker('C'));
            $router->apiSingleton('status', '/controller-status', $controller, shape(
                'only' => vec['update'],
            ));
            $router->get('/controller-closure', resource_route_action('closure'));
        })
        ->create();

    $rows = RouteRows::fromRoutes($app->routes());
    invariant(
        $made->value === 0 &&
            C\any(
                $rows,
                $row ==> $row['name'] === 'controllers.read' &&
                    ($row['action'] ?? null) ===
                        nameof ResourceRoutesController.'@show',
            ) &&
            C\any(
                $rows,
                $row ==> $row['path'] === '/controller-closure' &&
                    !\HH\Shapes::keyExists($row, 'action'),
            ),
        'Route listing exposes controller actions without resolving controllers or changing callback rows',
    );
    $blocked = await $app->handle(new Request(
        'GET',
        '/controllers/records/sample',
        '',
        dict['X-Deny' => 'yes'],
    ));
    $missing =
        await $app->handle(new Request('GET', '/controllers/records/other'));
    invariant(
        $blocked->status === 403 &&
            $missing->status === 410 &&
            $missing->body === 'missing' &&
            $made->value === 0,
        'Middleware and model binding reject requests before controller resolution',
    );

    foreach (
        vec[
            tuple('GET', '/controllers/records', 'list:1', 'GR'),
            tuple('GET', '/controllers/records/sample', 'sample:2', 'GRC'),
            tuple('PUT', '/controllers/records/sample', 'PUT:3', 'GR'),
            tuple('PATCH', '/controllers/records/sample', 'PATCH:4', 'GR'),
            tuple('PATCH', '/controller-status', 'PATCH:5', 'C'),
        ] as list($method, $path, $body, $stack)
    ) {
        $response = await $app->handle(new Request($method, $path));
        invariant(
            $response->status === 200 &&
                $response->body === $body &&
                ($response->headers['X-Singleton-Stack'] ?? null) === $stack,
            'Controller dispatch failed for %s %s',
            $method,
            $path,
        );
    }
}

final class NestedRoutesController implements HasMiddleware {
    public static function middleware(): vec<ControllerMiddlewareDefinition> {
        return vec[singleton_stack_marker('N')];
    }

    public function show(): Response {
        return new Response('nested', 200);
    }
}

async function controller_groups(): Awaitable<void> {
    ResourceRoutesController::$middlewareCalls = 0;
    $made = new Ref<int>(0);
    $app = Application::configure()
        ->withServices($services ==> {
            $services->bind<ResourceRoutesController>($_ ==> {
                $made->value++;
                return new ResourceRoutesController($made->value);
            });
            $services->singleton<NestedRoutesController>($_ ==> new NestedRoutesController());
        })
        ->withRouting(($router, $services) ==> {
            $show = async (
                ResourceRoutesController $controller,
                Request $request,
            ) ==> $controller->show(
                ($request->route() as nonnull)->parameter('item') as ResourceControllerRecord,
            );
            $update = async (
                ResourceRoutesController $controller,
                Request $request,
            ) ==> $controller->update($request);
            $actions = ControllerActions::forTypeWithMiddleware<ResourceRoutesController>(
                $services,
                dict[
                    'index' => async (ResourceRoutesController $controller, Request $_request) ==>
                        $controller->index(),
                    'show' => $show,
                    'update' => $update,
                ],
                dict['show' => vec[singleton_stack_marker('E')]],
            );
            $nested = ControllerActions::forTypeWithMiddleware<NestedRoutesController>(
                $services,
                dict[
                    'show' => async (NestedRoutesController $controller, Request $_request) ==>
                        $controller->show(),
                ],
            );
            $resource = ResourceController::forTypeWithMiddleware<ResourceRoutesController>(
                $services,
                dict[ResourceAction::UPDATE => $update],
                dict[ResourceAction::UPDATE => vec[singleton_stack_marker('Q')]],
            );
            $groupMarker = singleton_stack_marker('G');
            $shared = MiddlewareReference::alias('static-shared');
            $router->configureMiddlewarePriority(vec[$shared, $groupMarker], vec[], vec[]);
            $router->group(
                shape('prefix' => '/grouped', 'as' => 'grouped.', 'middleware' => vec[$groupMarker]),
                $group ==> {
                    $group->controller($actions)
                        ->group($scope ==> {
                            $read = $scope->named(Method::GET, 'read', '/items/{item:handle}', 'show')
                                ->bindModels(dict[
                                    'item' => RouteModelBinding::forModel<ResourceControllerRecord>(
                                        async (string $key, ?string $field) ==> {
                                            invariant($field === 'handle', 'Inline group controller field');
                                            return new ResourceControllerRecord($key);
                                        },
                                    ),
                                ]);
                            invariant(
                                $read->getControllerClass() === nameof ResourceRoutesController &&
                                    $read->getActionMethod() === 'show' &&
                                    $scope->url('grouped.read', dict['item' => 'sample']) === '/grouped/items/sample',
                                'Controller group supplies the class and named action',
                            );
                            $scope->match(vec[Method::PUT, Method::PATCH], '/items', 'update')
                                ->withoutMiddleware($shared)
                                ->name('update');
                            $scope->get('/closure', resource_route_action('closure'))->name('closure');
                            $scope->controller($nested)
                                ->group($inner ==> {
                                    $inner->get('/override', 'show')->name('override');
                                });
                            try {
                                $scope->controller($nested)
                                    ->group($inner ==> {
                                        $inner->get('/invalid', 'unknown');
                                    });
                                invariant_violation('Unregistered controller action must fail');
                            } catch (\InvalidArgumentException $error) {
                                invariant(Str\ends_with($error->getMessage(), '@unknown'), 'Unknown controller method');
                            }
                            $scope->addRoute(Method::GET, '/after', 'index')->name('after');
                            $scope->apiSingleton('prefs', '/prefs', $resource, shape('only' => vec['update']));
                        });
                },
            );
            try {
                $router->get('/no-group', 'index');
                invariant_violation('String controller action requires a group');
            } catch (\InvalidArgumentException $error) {
                invariant(Str\contains($error->getMessage(), 'controller group'), 'Controller scope was restored');
            }
            $router->get('/explicit-controller', $actions->action('index'));
            $router->aliasMiddleware('static-shared', singleton_stack_marker('S'));
            $router->middlewareGroup('static-members', vec[MiddlewareReference::alias('static-member')]);
            $router->aliasMiddleware('static-member', singleton_stack_marker('M'));
        })
        ->create();

    $rows = RouteRows::fromRoutes($app->routes());
    invariant(
        $made->value === 0 &&
            ResourceRoutesController::$middlewareCalls === 0 &&
            C\any(
                $rows,
                $row ==> $row['path'] === '/grouped/override' &&
                    ($row['action'] ?? null) ===
                        nameof NestedRoutesController.'@show',
            ) &&
            C\any(
                $rows,
                $row ==> $row['path'] === '/grouped/closure' &&
                    !\HH\Shapes::keyExists($row, 'action'),
            ) &&
            !C\any($rows, $row ==> $row['path'] === '/grouped/invalid'),
        'Listing grouped actions preserves metadata without constructing controllers or gathering middleware',
    );
    foreach (
        vec[
            tuple('GET', '/grouped/items/sample', 'sample:1', 'SGME'),
            tuple('PATCH', '/grouped/items', 'PATCH:2', 'GW'),
            tuple('GET', '/grouped/closure', 'closure', 'G'),
            tuple('GET', '/grouped/override', 'nested', 'GN'),
            tuple('GET', '/grouped/after', 'list:3', 'SG'),
            tuple('PATCH', '/grouped/prefs', 'PATCH:4', 'SGWQ'),
            tuple('GET', '/explicit-controller', 'list:5', 'S'),
        ] as list($method, $path, $body, $stack)
    ) {
        $response = await $app->handle(new Request($method, $path));
        invariant(
            $response->status === 200 &&
                $response->body === $body &&
                ($response->headers['X-Singleton-Stack'] ?? null) === $stack,
            'Controller group behavior failed for %s %s',
            $method,
            $path,
        );
    }
    invariant(
        ResourceRoutesController::$middlewareCalls === 5,
        'Static middleware ran once per matching controller request',
    );
}

final class InvokableRoutesController
    implements InvokableController, HasMiddleware {
    public function __construct(private int $instance) {}

    public static function middleware(): vec<ControllerMiddlewareDefinition> {
        return vec[
            (new ControllerMiddleware(singleton_stack_marker('I')))
                ->only('__invoke'),
            (new ControllerMiddleware(singleton_stack_marker('W')))
                ->except('__invoke'),
        ];
    }

    public async function invoke(Request $request): Awaitable<Response> {
        $record = $request->route()?->parameter('record')
            as ResourceControllerRecord;
        return new Response($record->handle.':'.$this->instance, 200);
    }
}

final class PlainInvokableRoutesController implements InvokableController {
    public function __construct(private int $instance) {}

    public async function invoke(Request $_request): Awaitable<Response> {
        return new Response('plain:'.$this->instance, 200);
    }
}

async function invokable_controller_routes(): Awaitable<void> {
    $made = new Ref(0);
    $app = Application::configure()
        ->withServices($services ==> {
            $services->bind<InvokableRoutesController>($_ ==> {
                $made->value++;
                return new InvokableRoutesController($made->value);
            });
            $services->bind<PlainInvokableRoutesController>($_ ==> {
                $made->value++;
                return new PlainInvokableRoutesController($made->value);
            });
        })
        ->withRouting(($router, $services) ==> {
            $router->group(
                shape(
                    'prefix' => '/invoke',
                    'as' => 'invoke.',
                    'middleware' => vec[singleton_stack_marker('G')],
                ),
                $group ==> {
                    $action = RouteAction::makeInvokableWithMiddleware<
                        InvokableRoutesController,
                    >($services, vec[singleton_stack_marker('P')]);
                    $group->named(
                        Method::GET,
                        'record',
                        '/records/{record:handle}',
                        $action,
                        vec[async (
                            Request $request,
                            \HackCompat\Handler $next,
                        ) ==> {
                            if ($request->header('X-Deny') === 'yes')
                                return new Response('denied', 403);
                            return await $next($request);
                        }],
                    )
                        ->bindModels(dict[
                            'record' => RouteModelBinding::forModel<
                                ResourceControllerRecord,
                            >(
                                async ($key, $field) ==> {
                                    invariant(
                                        $field === 'handle',
                                        'Invokable receives the configured model key',
                                    );
                                    return $key === 'ready'
                                        ? new ResourceControllerRecord($key)
                                        : null;
                                },
                            ),
                        ]);
                    $group->get(
                        '/plain',
                        RouteAction::makeInvokable<
                            PlainInvokableRoutesController,
                        >($services, vec[singleton_stack_marker('B')]),
                    );
                },
            );
        })
        ->create();

    $rows = RouteRows::fromRoutes($app->routes());
    invariant(
        $made->value === 0 &&
            C\any(
                $rows,
                $row ==> $row['path'] === '/invoke/records/{record}' &&
                    $row['name'] === 'invoke.record' &&
                    ($row['action'] ?? null) ===
                        nameof InvokableRoutesController.'@__invoke',
            ),
        'Invokable controller metadata is available without constructing it',
    );
    $denied = await $app->handle(
        new Request(
            'GET',
            '/invoke/records/ready',
            '',
            dict['X-Deny' => 'yes'],
        ),
    );
    $missing =
        await $app->handle(new Request('GET', '/invoke/records/missing'));
    invariant(
        $denied->status === 403 &&
            $missing->status === 404 &&
            $made->value === 0,
        'Middleware and binding can stop an invokable route before resolution',
    );

    $record = await $app->handle(new Request('GET', '/invoke/records/ready'));
    $plain = await $app->handle(new Request('GET', '/invoke/plain'));
    invariant(
        $record->body === 'ready:1' &&
            ($record->headers['X-Singleton-Stack'] ?? null) === 'GIP' &&
            $plain->body === 'plain:2' &&
            ($plain->headers['X-Singleton-Stack'] ?? null) === 'GB' &&
            $made->value === 2,
        'Invokable controllers receive bound requests and selected middleware',
    );
}

async function bulk_resource_routes(): Awaitable<void> {
    $app = Application::configure()
        ->withServices($services ==> {
            $services->bind<ResourceRoutesController>(
                $_ ==> new ResourceRoutesController(17),
            );
        })
        ->withRouting(($router, $services) ==> {
            $controller = ResourceController::forType<ResourceRoutesController>(
                $services,
                dict[
                    ResourceAction::INDEX => async (
                        ResourceRoutesController $action,
                        Request $_request,
                    ) ==> $action->index(),
                    ResourceAction::SHOW => async (
                        ResourceRoutesController $action,
                        Request $request,
                    ) ==> $action->show(
                        new ResourceControllerRecord(
                            $request->route()?->originalParameter('id') ??
                                'singleton',
                        ),
                    ),
                    ResourceAction::UPDATE => async (
                        ResourceRoutesController $action,
                        Request $request,
                    ) ==> $action->update($request),
                ],
            );
            $router->group(
                shape('prefix' => '/bulk', 'as' => 'batch.', 'middleware' => vec[singleton_stack_marker('G')]),
                $group ==> {
                    $group->resources(
                        dict[
                            'posts' => $controller,
                            'pages' => shape(
                                'index' => resource_route_action('pages'),
                            ),
                        ],
                        shape('only' => vec['index']),
                    );
                    $group->apiResources(
                        dict['notes' => $controller],
                        shape('except' => vec['store', 'destroy']),
                    );
                    $group->singletons(
                        dict['account' => $controller],
                        shape('only' => vec['show']),
                    );
                    $group->apiSingletons(
                        dict[
                            'plan' => shape(
                                'store' => resource_route_action('new'),
                                'show' => resource_route_action('plan'),
                                'update' => resource_route_action('updated'),
                            ),
                        ],
                        shape('creatable' => true, 'except' => vec['destroy']),
                    );
                },
            );
        })
        ->create();

    $names = Vec\map($app->routes(), $route ==> $route->getName());
    invariant(
        $names ===
            vec[
                'batch.posts.index',
                'batch.pages.index',
                'batch.notes.index',
                'batch.notes.show',
                'batch.notes.update',
                'batch.account.show',
                'batch.plan.show',
                'batch.plan.update',
                'batch.plan.store',
            ],
        'Bulk resources use the inferred paths and preserve action selection',
    );
    foreach (
        vec[
            tuple('GET', '/bulk/posts', 'list:17'),
            tuple('GET', '/bulk/pages', 'pages'),
            tuple('GET', '/bulk/notes/ready', 'ready:17'),
            tuple('PATCH', '/bulk/notes/ready', 'PATCH:17'),
            tuple('GET', '/bulk/account', 'singleton:17'),
            tuple('POST', '/bulk/plan', 'new'),
        ] as list($method, $path, $body)
    ) {
        $response = await $app->handle(new Request($method, $path));
        invariant(
            $response->status === 200 &&
                $response->body === $body &&
                ($response->headers['X-Singleton-Stack'] ?? null) === 'G',
            'Bulk registrations dispatch %s %s through their enclosing group',
            $method,
            $path,
        );
    }
}

function resource_route_action(
    string $action,
    string $parameter = 'id',
): \HackCompat\Handler {
    return async (Request $request) ==> {
        $route = $request->route() as nonnull;
        $value = $route->originalParameter($parameter);
        return new Response(
            $action.($value is null ? '' : ':'.$value),
            200,
            dict[
                'X-Route-Name' => $route->getName() ?? '',
                'X-Route-Methods' => Str\join($route->methods(), ', '),
            ],
        );
    };
}

function singleton_stack_marker(string $name): Middleware {
    return async (Request $request, \HackCompat\Handler $next) ==> {
        $reply = await $next($request);
        $reply->headers['X-Singleton-Stack'] =
            $name.($reply->headers['X-Singleton-Stack'] ?? '');
        return $reply;
    };
}

async function pending_resource_routes(): Awaitable<void> {
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $captured = MiddlewareReference::alias('captured');
        $common = MiddlewareReference::alias('common');
        $excluded = MiddlewareReference::alias('excluded');
        $router
            ->aliasMiddleware('captured', singleton_stack_marker('O'))
            ->aliasMiddleware('common', singleton_stack_marker('P'))
            ->aliasMiddleware('excluded', singleton_stack_marker('X'));
        $held = new Ref<?PendingResourceRegistration>(null);
        $router->group(
            shape(
                'prefix' => '/v5',
                'as' => 'v5.',
                'middleware' => vec[$captured],
            ),
            $outer ==> {
                $outer->group(
                    shape(
                        'prefix' => '/nested',
                        'as' => 'nested.',
                        'middleware' => vec[singleton_stack_marker('I')],
                    ),
                    $group ==> {
                        $held->value = $group
                            ->pendingApiResource('teams.items', null, shape(
                                'index' =>
                                    resource_route_action('index', 'team'),
                                'show' =>
                                    resource_route_action('show', 'item_id'),
                            ))
                            ->only(vec['index', 'show', 'update'])
                            ->except('update')
                            ->names(dict['index' => 'browse'])
                            ->name('show', 'find')
                            ->parameters(dict['teams' => 'team'])
                            ->parameter('items', 'item-id')
                            ->middleware(vec[$common, $excluded])
                            ->middlewareFor('show', vec[
                                MiddlewareReference::alias('common'),
                                singleton_stack_marker('E'),
                            ])
                            ->withoutMiddleware($excluded)
                            ->withoutMiddlewareFor('show', $captured)
                            ->where(dict[
                                'item_id' => $item ==> $item === 'accepted',
                            ]);
                    },
                );
            },
        );
        invariant(
            $router->getRoutes()->getRoutes() === vec[],
            'Pending routes require explicit registration',
        );
        $pending = $held->value as nonnull;
        $router->group(
            shape(
                'prefix' => '/ambient',
                'as' => 'ambient.',
                'middleware' => vec[singleton_stack_marker('A')],
            ),
            $group ==> {
                $registered = $pending->register();
                invariant(
                    $registered === $pending->register() &&
                        Vec\map($registered, $route ==> $route->getName()) ===
                            vec['v5.nested.browse', 'v5.nested.find'] &&
                        $group->url(
                            'v5.nested.find',
                            dict['team' => 'one two', 'item_id' => 'accepted'],
                        ) ===
                            '/v5/nested/teams/one%20two/items/accepted',
                    'Registration uses the captured group and produces the same routes on retry',
                );
                $ambient = $group
                    ->get('/check', resource_route_action('ambient'))
                    ->name('check');
                invariant(
                    $ambient->getName() === 'ambient.check',
                    'Registration restores the active group',
                );
            },
        );

        $api = $router->pendingApiResource(
            'photos',
            null,
            shape(
                'index' => resource_route_action('photos index'),
                'store' => resource_route_action('photos store'),
                'show' => resource_route_action('photos show'),
                'update' => resource_route_action('photos update'),
                'destroy' => resource_route_action('photos destroy'),
            ),
            shape('parameters' => dict['photos' => 'photo']),
        )
            ->register();
        $avatar = $router->pendingApiSingleton(
            'avatar',
            null,
            shape(
                'show' => resource_route_action('avatar show'),
                'update' => resource_route_action('avatar update'),
                'store' => resource_route_action('avatar store'),
                'destroy' => resource_route_action('avatar destroy'),
            ),
            shape('as' => 'media'),
        )
            ->creatable()
            ->register();
        $settings = $router->pendingSingleton('settings', null, shape(
            'show' => resource_route_action('settings show'),
            'destroy' => resource_route_action('settings destroy'),
        ))
            ->destroyable()
            ->only(vec['show', 'destroy'])
            ->names('preferences')
            ->register();
        invariant(
            Vec\map($api, $route ==> $route->getName()) ===
                vec[
                    'photos.index',
                    'photos.store',
                    'photos.show',
                    'photos.update',
                    'photos.destroy',
                ] &&
                Vec\map($avatar, $route ==> $route->getName()) ===
                    vec[
                        'media.avatar.show',
                        'media.avatar.update',
                        'media.avatar.store',
                        'media.avatar.destroy',
                    ] &&
                Vec\map($settings, $route ==> $route->getName()) ===
                    vec['preferences.show', 'preferences.destroy'],
            'Pending API defaults and singleton lifecycle flags select the expected actions',
        );
    })
        ->create();

    $base = '/v5/nested/teams/one%20two/items';
    foreach (
        vec[
            tuple('GET', $base, 200, 'index:one two', 'OIP'),
            tuple('GET', $base.'/accepted', 200, 'show:accepted', 'IPE'),
            tuple('GET', $base.'/blocked', 404, null, ''),
            tuple('PATCH', $base.'/accepted', 405, null, ''),
            tuple('GET', '/ambient/check', 200, 'ambient', 'A'),
            tuple('GET', '/photos/7/edit', 404, null, ''),
            tuple('POST', '/avatar', 200, 'avatar store', ''),
            tuple('GET', '/avatar/create', 404, null, ''),
            tuple('DELETE', '/settings', 200, 'settings destroy', ''),
        ] as list($method, $uri, $status, $body, $stack)
    ) {
        $response = await $app->handle(new Request($method, $uri));
        invariant(
            $response->status === $status &&
                ($body is null || $response->body === $body) &&
                ($response->headers['X-Singleton-Stack'] ?? '') === $stack,
            '%s %s dispatches the selected action with captured and per-action middleware',
            $method,
            $uri,
        );
    }
}

function pending_resource_rollbacks(): void {
    $router = new Router();
    $original = $router->named(
        Method::GET,
        'original',
        '/staged/{team?}',
        resource_route_action('original'),
    );
    $partial = $router->pendingResource('staged', '/staged/{team?}', shape(
        'index' => resource_route_action('replacement'),
        'show' => resource_route_action('invalid'),
    ))
        ->only(vec['index', 'show']);
    try {
        $partial->register();
        throw new \LogicException(
            'Expected the optional parameter in the member URI to fail',
        );
    } catch (\HH\InvariantException $_) {
        invariant(
            $router->getRoutes()->getRoutes() === vec[$original] &&
                $router->url('original', dict[]) === '/staged',
            'A later invalid route restores the original route and name',
        );
    }
    $index = $partial->only('index')->register();
    invariant(
        $index[0]->getName() === 'staged.index' &&
            $router->getRoutes()->getRoutes() === $index,
        'A failed registration can be corrected and retried',
    );

    $nested = $router->pendingSingleton('nested', null, shape(
        'show' => resource_route_action('nested'),
    ))
        ->only('show');
    try {
        $router->loadRoutes($loading ==> {
            invariant(
                $nested->register()[0]->getName() === 'nested.show' &&
                    C\count($loading->getRoutes()->getRoutes()) === 2,
                'A pending route is visible within its route loader',
            );
            throw new \RuntimeException('Failed loader');
        });
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'Failed loader' &&
                $router->getRoutes()->getRoutes() === $index,
            'An enclosing route loader rolls back its pending routes',
        );
    }
    $fresh = $nested->register();
    invariant(
        $router->getRoutes()->getRoutes() === Vec\concat($index, $fresh),
        'A rolled-back pending object can register fresh routes',
    );
}

async function shallow_resource_routes(): Awaitable<void> {
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->group(
            shape(
                'prefix' => '/v6/{region}',
                'as' => 'v6.',
                'middleware' => vec[singleton_stack_marker('S')],
            ),
            $group ==> {
                $routes = $group->pendingResource(
                    'admin/owners.projects.tasks',
                    null,
                    shape(
                        'index' => resource_route_action('index', 'project'),
                        'create' => resource_route_action('create', 'owner'),
                        'store' => resource_route_action('store', 'project'),
                        'show' => resource_route_action('show', 'task_id'),
                        'edit' => resource_route_action('edit', 'task_id'),
                        'update' => resource_route_action('update', 'task_id'),
                        'destroy' =>
                            resource_route_action('destroy', 'task_id'),
                    ),
                )
                    ->parameters(dict[
                        'owners' => 'owner',
                        'projects' => 'project',
                        'tasks' => 'task-id',
                    ])
                    ->name('update', 'tasks.change')
                    ->where(dict[
                        'owner' => $owner ==> $owner === 'team',
                        'task_id' => $task ==> $task === '123',
                    ])
                    ->shallow()
                    ->register();
                $collection =
                    '/v6/{region}/admin/owners/{owner}/projects/{project}/tasks';
                $member = '/v6/{region}/admin/tasks/{task_id}';
                invariant(
                    Vec\map($routes, $route ==> $route->uri()) ===
                        vec[
                            $collection,
                            $collection.'/create',
                            $collection,
                            $member,
                            $member.'/edit',
                            $member,
                            $member,
                        ] &&
                        Vec\map($routes, $route ==> $route->getName()) ===
                            vec[
                                'v6.owners.projects.tasks.index',
                                'v6.owners.projects.tasks.create',
                                'v6.owners.projects.tasks.store',
                                'v6.tasks.show',
                                'v6.tasks.edit',
                                'v6.tasks.change',
                                'v6.tasks.destroy',
                            ] &&
                        $group->url(
                            'v6.tasks.change',
                            dict['region' => 'north', 'task_id' => '123'],
                        ) ===
                            '/v6/north/admin/tasks/123',
                    'Shallow member routes retain the group and slash prefixes and member-specific route names',
                );
            },
        );
        $deep = $router->pendingApiResource('owners.notes', null, shape(
            'show' => resource_route_action('deep show'),
        ))
            ->parameter('owners', 'owner')
            ->shallow()
            ->shallow(false)
            ->only('show')
            ->register();
        $shallow = $router->resource(
            'owners.events',
            null,
            shape(
                'show' => resource_route_action('immediate show'),
            ),
            shape(
                'parameters' => dict['owners' => 'owner'],
                'only' => vec['show'],
                'shallow' => true,
            ),
        );
        invariant(
            $deep[0]->uri() === '/owners/{owner}/notes/{id}' &&
                $deep[0]->getName() === 'owners.notes.show' &&
                $shallow[0]->uri() === '/events/{id}' &&
                $shallow[0]->getName() === 'events.show',
            'Shallow routing is opt-in for immediate and pending resources',
        );
    })
        ->create();

    $base = '/v6/north/admin/owners/team/projects/blue/tasks';
    $item = '/v6/north/admin/tasks/123';
    foreach (
        vec[
            tuple('GET', $base, 200, 'index:blue', 'S'),
            tuple('GET', $base.'/create', 200, 'create:team', 'S'),
            tuple('POST', $base, 200, 'store:blue', 'S'),
            tuple('GET', $base.'/123', 404, null, ''),
            tuple(
                'GET',
                '/v6/north/admin/owners/other/projects/blue/tasks',
                404,
                null,
                '',
            ),
            tuple('GET', $item, 200, 'show:123', 'S'),
            tuple('GET', $item.'/edit', 200, 'edit:123', 'S'),
            tuple('PUT', $item, 200, 'update:123', 'S'),
            tuple('PATCH', $item, 200, 'update:123', 'S'),
            tuple('DELETE', $item, 200, 'destroy:123', 'S'),
            tuple('GET', '/v6/north/admin/tasks/other', 404, null, ''),
            tuple('GET', '/owners/team/notes/4', 200, 'deep show:4', ''),
            tuple('GET', '/events/4', 200, 'immediate show:4', ''),
        ] as list($method, $uri, $status, $body, $stack)
    ) {
        $reply = await $app->handle(new Request($method, $uri));
        invariant(
            $reply->status === $status &&
                ($body is null || $reply->body === $body) &&
                ($reply->headers['X-Singleton-Stack'] ?? '') === $stack,
            '%s %s selects the expected shallow or nested route',
            $method,
            $uri,
        );
    }
}

async function resource_route_constraints(): Awaitable<void> {
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $render = resource_route_action('constrained');
        $range = $router->get('/range/{region}/{year}/{month}/{tag}', $render)
            ->whereAlpha('region')
            ->whereNumber(vec['year', 'month'])
            ->whereAlphaNumeric('tag');
        $choices = $router->get('/choices/{code}', $render)
            ->whereIn(
                'code',
                vec[WorkerStopReason::TimedOut, 'a.b', 'zero|one', 7],
            );
        $ids = $router->get('/ids/{uuid}/{ulid}', $render)
            ->whereUuid('uuid')
            ->whereUlid('ulid');
        $router->named(Method::GET, 'override', '/override/{code}', $render)
            ->whereAlpha('code');
        $router->whereRouteParameter(
            'override',
            'code',
            $code ==> $code === '7',
        );
        $router
            ->fallback(resource_route_action('fallback', 'fallbackPlaceholder'))
            ->whereIn('fallbackPlaceholder', vec['allowed/path']);
        $events = $router
            ->pendingApiResource('events', null, shape('show' => $render))
            ->only('show')
            ->whereNumber('id')
            ->register();
        $profile = $router->pendingSingleton(
            'teams.projects.profile',
            null,
            shape('show' => $render),
        )
            ->only('show')
            ->parameters(dict['teams' => 'team', 'projects' => 'project'])
            ->whereAlpha('team')
            ->whereNumber('project')
            ->register();
        invariant(
            C\count($range->wheres) === 4 &&
                C\count($choices->wheres) === 1 &&
                C\count($ids->wheres) === 2 &&
                C\contains_key($events[0]->wheres, 'id') &&
                C\contains_key($profile[0]->wheres, 'project') &&
                !C\contains_key($profile[0]->wheres, 'team'),
            'Route helper calls add constraints and pending calls replace the current map',
        );
    })
        ->create();

    $uuid = '550E8400-e29b-41d4-a716-446655440000';
    $ulid = '01arz3ndektsv4rrffq69g5fav';
    foreach (
        dict[
            '/range/north/2026/06/a8' => 200,
            '/range/north2/2026/06/a8' => 404,
            '/range/north/2026/+6/a8' => 404,
            '/range/north/2026/06/a-8' => 404,
            '/choices/timed_out' => 200,
            '/choices/a.b' => 200,
            '/choices/axb' => 404,
            '/choices/zero%7Cone' => 200,
            '/choices/zero' => 404,
            '/choices/7' => 200,
            '/choices/07' => 404,
            '/ids/'.$uuid.'/'.$ulid => 200,
            '/ids/invalid/'.$ulid => 404,
            '/ids/'.$uuid.'/81arz3ndektsv4rrffq69g5fav' => 404,
            '/ids/'.$uuid.'/01arz3ndektsv4rrffq69g5fai' => 404,
            '/override/7' => 200,
            '/override/abc' => 404,
            '/allowed/path' => 200,
            '/other/path' => 404,
            '/events/123' => 200,
            '/events/later' => 404,
            '/teams/7/projects/123/profile' => 200,
            '/teams/7/projects/later/profile' => 404,
        ] as $uri => $status
    ) {
        $response = await $app->handle(new Request('GET', $uri));
        invariant(
            $response->status === $status,
            'Constraint result for %s',
            $uri,
        );
    }
}

async function singleton_resource_routes(): Awaitable<void> {
    $first = MiddlewareReference::alias('singletons-first');
    $last = MiddlewareReference::alias('singletons-last');
    $app = Application::configure()
        ->withMiddlewareConfiguration($middleware ==> {
            $middleware->alias(dict[
                'singletons-first' => singleton_stack_marker('first'),
                'singletons-last' => singleton_stack_marker('last'),
            ])
                ->priority(vec[$first, $last]);
        })
        ->withRouting(($router, $_services) ==> {
            $profile = $router->singleton('profile', '/profile/', shape(
                'show' => resource_route_action('profile show'),
                'edit' => resource_route_action('profile edit'),
                'update' => resource_route_action('profile update'),
            ));
            invariant(
                Vec\map($profile, $route ==> $route->getName()) ===
                    vec['profile.show', 'profile.edit', 'profile.update'] &&
                    $router->url('profile.show', dict[]) === '/profile' &&
                    $profile[2]->methods() === vec[Method::PUT, Method::PATCH],
                'Default singletons have three named routes and no item placeholder',
            );

            $router->group(
                shape(
                    'prefix' => '/v2',
                    'as' => 'v2.',
                    'middleware' => vec[$last],
                ),
                $group ==> {
                    $photo = $group->singleton(
                        'accounts.photo',
                        '/accounts/{owner}/photo',
                        shape(
                            'show' =>
                                resource_route_action('photo show', 'owner'),
                            'edit' =>
                                resource_route_action('photo edit', 'owner'),
                            'update' =>
                                resource_route_action('photo update', 'owner'),
                            'create' =>
                                resource_route_action('photo create', 'owner'),
                            'store' =>
                                resource_route_action('photo store', 'owner'),
                            'destroy' =>
                                resource_route_action('photo destroy', 'owner'),
                        ),
                        shape(
                            'creatable' => true,
                            'middleware' => vec[$first],
                            'as' => 'manage',
                            'names' => dict['edit' => 'photo.change'],
                        ),
                    );
                    $photo[0]->withoutMiddleware($last);
                    invariant(
                        Vec\map($photo, $route ==> $route->getName()) ===
                            vec[
                                'v2.manage.accounts.photo.show',
                                'v2.photo.change',
                                'v2.manage.accounts.photo.update',
                                'v2.manage.accounts.photo.create',
                                'v2.manage.accounts.photo.store',
                                'v2.manage.accounts.photo.destroy',
                            ] &&
                            $group->url(
                                'v2.photo.change',
                                dict['owner' => 'team 1'],
                            ) ===
                                '/v2/accounts/team%201/photo/edit',
                        'Creatable singletons add actions with parent paths and configured route names',
                    );
                },
            );

            $api = $router->apiSingleton(
                'avatar',
                '/avatar',
                shape(
                    'show' => resource_route_action('avatar show'),
                    'update' => resource_route_action('avatar update'),
                    'store' => resource_route_action('avatar store'),
                ),
                shape(
                    'creatable' => true,
                    'except' => vec['destroy'],
                ),
            );
            $deletable = $router->singleton(
                'settings',
                '/settings',
                shape(
                    'show' => resource_route_action('settings show'),
                    'destroy' => resource_route_action('settings destroy'),
                ),
                shape(
                    'creatable' => false,
                    'destroyable' => true,
                    'only' => vec['destroy', 'show', 'create'],
                ),
            );
            invariant(
                Vec\map($api, $route ==> $route->getName()) ===
                    vec['avatar.show', 'avatar.update', 'avatar.store'] &&
                    Vec\map($deletable, $route ==> $route->getName()) ===
                        vec['settings.show', 'settings.destroy'],
                'API and action filters restrict the enabled singleton routes',
            );

            $count = C\count($router->getRoutes()->getRoutes());
            try {
                $router->singleton('broken', '/broken', shape(
                    'show' => resource_route_action('broken show'),
                ));
                invariant_violation(
                    'A selected singleton action must be supplied',
                );
            } catch (\HH\InvariantException $error) {
                invariant(
                    $error->getMessage() ===
                        'Missing resource action broken.edit' &&
                        C\count($router->getRoutes()->getRoutes()) === $count,
                    'A missing action leaves the route table unchanged',
                );
            }
        })
        ->create();

    foreach (
        vec[
            tuple('GET', '/profile', 200, 'profile show', ''),
            tuple('HEAD', '/profile', 200, '', ''),
            tuple('PATCH', '/profile', 200, 'profile update', ''),
            tuple('POST', '/profile', 405, null, ''),
            tuple('GET', '/profile/create', 404, null, ''),
            tuple('GET', '/profile/42', 404, null, ''),
            tuple(
                'GET',
                '/v2/accounts/team%201/photo',
                200,
                'photo show:team 1',
                'first',
            ),
            tuple(
                'GET',
                '/v2/accounts/team%201/photo/create',
                200,
                'photo create:team 1',
                'firstlast',
            ),
            tuple(
                'PUT',
                '/v2/accounts/team%201/photo',
                200,
                'photo update:team 1',
                'firstlast',
            ),
            tuple(
                'DELETE',
                '/v2/accounts/team%201/photo',
                200,
                'photo destroy:team 1',
                'firstlast',
            ),
            tuple('POST', '/avatar', 200, 'avatar store', ''),
            tuple('GET', '/avatar/edit', 404, null, ''),
            tuple('DELETE', '/avatar', 405, null, ''),
            tuple('DELETE', '/settings', 200, 'settings destroy', ''),
            tuple('POST', '/settings', 405, null, ''),
        ] as list($method, $uri, $status, $body, $stack)
    ) {
        $reply = await $app->handle(new Request($method, $uri));
        invariant(
            $reply->status === $status &&
                ($body is null || $reply->body === $body) &&
                ($reply->headers['X-Singleton-Stack'] ?? '') === $stack,
            '%s %s dispatches the named singleton action and its middleware',
            $method,
            $uri,
        );
    }
}

async function inferred_singleton_routes(): Awaitable<void> {
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->group(
            shape('prefix' => '/v3/{tenant}', 'as' => 'v3.'),
            $group ==> {
                $render = async (Request $request) ==> {
                    $route = $request->route() as nonnull;
                    return Response::json(dict[
                        'tenant' => $route->originalParameter('tenant'),
                        'account' => $route->originalParameter('account'),
                        'team' => $route->originalParameter('team_id'),
                        'photo' => $route->originalParameter('photo'),
                        'name' => $route->getName(),
                    ]);
                };
                $routes = $group->apiSingleton(
                    'media/accounts.team-members.photo',
                    null,
                    shape('show' => $render, 'update' => $render),
                    shape(
                        'parameters' => dict[
                            'accounts' => 'account',
                            'team-members' => 'team-id',
                            'photo' => 'unused',
                        ],
                    ),
                );
                $path =
                    '/v3/{tenant}/media/accounts/{account}/team-members/{team_id}/photo';
                $name = 'v3.accounts.team-members.photo';
                invariant(
                    Vec\map($routes, $route ==> $route->uri()) ===
                        vec[$path, $path] &&
                        Vec\map($routes, $route ==> $route->getName()) ===
                            vec[$name.'.show', $name.'.update'] &&
                        $group->url(
                            $name.'.show',
                            dict[
                                'tenant' => 'red',
                                'account' => 'north 1',
                                'team_id' => 'blue',
                            ],
                        ) ===
                            '/v3/red/media/accounts/north%201/team-members/blue/photo',
                    'Inferred URIs separate the prefix and retain only parent placeholders',
                );
            },
        );
        $root = $router->singleton(
            'profile',
            null,
            shape('show' => resource_route_action('profile inferred')),
            shape('only' => vec['show']),
        );
        invariant(
            $root[0]->uri() === '/profile' &&
                $root[0]->getName() === 'profile.show',
            'A standalone inferred singleton uses its name as the URI',
        );
        $before = C\count($router->getRoutes()->getRoutes());
        foreach (
            vec[
                tuple(
                    'accounts.photo',
                    dict[],
                    'Missing resource parent parameter for accounts',
                ),
                tuple(
                    'accounts.teams.photo',
                    dict['accounts' => 'same-id', 'teams' => 'same_id'],
                    'Duplicate resource parent parameter same_id',
                ),
                tuple('media//photo', dict[], 'Invalid resource segment '),
            ] as list($name, $parameters, $message)
        ) {
            try {
                $router->singleton(
                    $name,
                    null,
                    shape('show' => resource_route_action('invalid')),
                    shape('only' => vec['show'], 'parameters' => $parameters),
                );
                invariant_violation(
                    'Invalid singleton URI inference must fail',
                );
            } catch (\HH\InvariantException $error) {
                invariant(
                    $error->getMessage() === $message &&
                        C\count($router->getRoutes()->getRoutes()) === $before,
                    'Invalid inferred URIs leave the route table intact',
                );
            }
        }
    })
        ->create();

    $base = '/v3/red/media/accounts/north%201/team-members/blue/photo';
    foreach (dict['GET' => 'show', 'PATCH' => 'update'] as $verb => $suffix) {
        $response = await $app->handle(new Request($verb, $base));
        invariant(
            $response->status === 200 &&
                $response->body ===
                    '{"tenant":"red","account":"north 1","team":"blue","photo":null,'.
                    '"name":"v3.accounts.team-members.photo.'.
                    $suffix.
                    '"}',
            'The routed action receives each decoded parent and no child identifier',
        );
    }
    $child = await $app->handle(new Request('GET', $base.'/unexpected'));
    invariant($child->status === 404, 'No child member route is inferred');
}

async function inferred_collection_resource_routes(): Awaitable<void> {
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->group(
            shape('prefix' => '/v4', 'as' => 'v4.'),
            $group ==> {
                $staff = $group->resource(
                    'manage/teams.staff',
                    null,
                    shape(
                        'index' =>
                            resource_route_action('staff index', 'team_id'),
                        'create' =>
                            resource_route_action('staff create', 'team_id'),
                        'store' =>
                            resource_route_action('staff store', 'team_id'),
                        'show' =>
                            resource_route_action('staff show', 'member_id'),
                        'edit' =>
                            resource_route_action('staff edit', 'member_id'),
                        'update' =>
                            resource_route_action('staff update', 'member_id'),
                        'destroy' =>
                            resource_route_action('staff destroy', 'member_id'),
                    ),
                    shape(
                        'parameters' =>
                            dict['teams' => 'team_id', 'staff' => 'member-id'],
                        'names' => dict['update' => 'staff.revise'],
                    ),
                );

                $base = '/v4/manage/teams/{team_id}/staff';
                $item = $base.'/{member_id}';
                invariant(
                    Vec\map($staff, $route ==> $route->uri()) ===
                        vec[
                            $base,
                            $base.'/create',
                            $base,
                            $item,
                            $item.'/edit',
                            $item,
                            $item,
                        ] &&
                        Vec\map($staff, $route ==> $route->getName()) ===
                            vec[
                                'v4.teams.staff.index',
                                'v4.teams.staff.create',
                                'v4.teams.staff.store',
                                'v4.teams.staff.show',
                                'v4.teams.staff.edit',
                                'v4.staff.revise',
                                'v4.teams.staff.destroy',
                            ] &&
                        $group->url(
                            'v4.teams.staff.index',
                            dict['team_id' => 'red 1'],
                        ) ===
                            '/v4/manage/teams/red%201/staff' &&
                        $group->url('v4.staff.revise', dict[
                            'team_id' => 'red 1',
                            'member_id' => 'desk 2',
                        ]) ===
                            '/v4/manage/teams/red%201/staff/desk%202',
                    'Inferred collections and members retain canonical paths, order and names',
                );
            },
        );
        $router->apiResource(
            'teams.activity',
            null,
            shape(
                'index' => resource_route_action('activity index', 'team'),
                'store' => resource_route_action('activity store', 'team'),
                'show' => resource_route_action('activity show'),
                'update' => resource_route_action('activity update'),
                'destroy' => resource_route_action('activity destroy'),
            ),
            shape('parameters' => dict['teams' => 'team']),
        );

        $router->resource(
            'organizations.members',
            null,
            shape(
                'index' => resource_route_action('organization index'),
            ),
            shape(
                'only' => vec['index'],
                'parameters' => dict['organizations' => 'id'],
            ),
        );

        $explicit = $router->resource(
            'source.named',
            '/physical',
            shape(
                'show' => resource_route_action('explicit show', 'record_id'),
            ),
            shape(
                'only' => vec['show'],
                'parameters' => dict['named' => 'record-id'],
            ),
        );
        invariant(
            $explicit[0]->uri() === '/physical/{record_id}' &&
                $explicit[0]->getName() === 'source.named.show',
            'An explicit path remains independent of the qualified name',
        );

        $before = C\count($router->getRoutes()->getRoutes());
        try {
            $router->resource(
                'organizations.labels',
                null,
                shape(
                    'index' => resource_route_action('labels index'),
                    'show' => resource_route_action('labels show'),
                ),
                shape(
                    'only' => vec['index', 'show'],
                    'parameters' => dict['organizations' => 'id'],
                ),
            );
            invariant_violation(
                'A member parameter cannot duplicate a parent parameter',
            );
        } catch (\HH\InvariantException $error) {
            invariant(
                $error->getMessage() ===
                    'Duplicate parameter in inferred resource route /organizations/{id}/labels/{id}' &&
                    C\count($router->getRoutes()->getRoutes()) === $before,
                'A conflicting member parameter leaves all routes unregistered',
            );
        }
    })
        ->create();

    $staff = '/v4/manage/teams/red%201/staff';
    foreach (
        vec[
            tuple('GET', $staff, 200, 'staff index:red 1'),
            tuple('GET', $staff.'/create', 200, 'staff create:red 1'),
            tuple('POST', $staff, 200, 'staff store:red 1'),
            tuple('GET', $staff.'/desk%202', 200, 'staff show:desk 2'),
            tuple('GET', $staff.'/desk%202/edit', 200, 'staff edit:desk 2'),
            tuple('PUT', $staff.'/desk%202', 200, 'staff update:desk 2'),
            tuple('PATCH', $staff.'/desk%202', 200, 'staff update:desk 2'),
            tuple('DELETE', $staff.'/desk%202', 200, 'staff destroy:desk 2'),
            tuple('GET', '/teams/red/activity', 200, 'activity index:red'),
            tuple('PATCH', '/teams/red/activity/9', 200, 'activity update:9'),
            tuple('GET', '/teams/red/activity/9/edit', 404, null),
            tuple(
                'GET',
                '/organizations/sales/members',
                200,
                'organization index:sales',
            ),
            tuple('GET', '/physical/3', 200, 'explicit show:3'),
        ] as list($method, $uri, $status, $body)
    ) {
        $response = await $app->handle(new Request($method, $uri));
        invariant(
            $response->status === $status &&
                ($body is null || $response->body === $body),
            '%s %s dispatches the expected resource action',
            $method,
            $uri,
        );
    }
}

function resource_verbs_and_parameters(): void {
    $router = new Router();
    $tapped = new Ref(false);
    $router->tap($r ==> {
        $tapped->value = C\is_empty($r->getRoutes()->getRoutes());
    })
        ->resourceParameters(dict['photos' => 'photo_id']);
    $verbs =
        $router->resourceVerbs(dict['create' => 'crear', 'edit' => 'editar']);
    try {
        $routes = $router->resource(
            'photos',
            null,
            shape(
                'create' => resource_route_action('create'),
                'edit' => resource_route_action('edit'),
            ),
            shape('only' => vec['create', 'edit']),
        );
        $uris = Vec\map($routes, $route ==> $route->uri());
        invariant(
            $tapped->value &&
                $verbs === dict['create' => 'crear', 'edit' => 'editar'] &&
                \Illuminate\Routing\ResourceRegistrar::getParameters() ===
                    dict['photos' => 'photo_id'] &&
                $uris === vec['/photos/crear', '/photos/{photo_id}/editar'],
            'Resource verbs and global parameters shape inferred URIs',
        );
    } finally {
        $router->resourceVerbs(dict['create' => 'create', 'edit' => 'edit']);
        $router->resourceParameters();
    }
    invariant(
        \Illuminate\Routing\ResourceRegistrar::verbs() ===
            dict['create' => 'create', 'edit' => 'edit'] &&
            C\is_empty(\Illuminate\Routing\ResourceRegistrar::getParameters()),
        'Resource verbs and parameters reset',
    );
}

<<__EntryPoint>>
async function resource_route_tests(): Awaitable<void> {
    resource_verbs_and_parameters();
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->group(
            shape(
                'prefix' => '/v2',
                'as' => 'v2.',
                'middleware' => vec[
                    async (Request $request, \HackCompat\Handler $next) ==> {
                        $response = await $next($request);
                        $response->headers['X-Group'] = 'v2';
                        return $response;
                    },
                ],
            ),
            (Router $group) ==> {
                $resource = $group->resource(
                    'members',
                    '/members',
                    shape(
                        'index' => resource_route_action('index'),
                        'create' => resource_route_action('create'),
                        'store' => resource_route_action('store'),
                        'show' => resource_route_action('show', 'member_key'),
                        'edit' => resource_route_action('edit', 'member_key'),
                        'update' => resource_route_action('update', 'member_key'),
                        'destroy' => resource_route_action('destroy', 'member_key'),
                    ),
                    shape(
                        'names' => dict['update' => 'members.replace'],
                        'parameters' => dict['members' => 'member-key'],
                        'middleware' => vec[async (
                            Request $request,
                            \HackCompat\Handler $next,
                        ) ==> {
                            $response = await $next($request);
                            $response->headers['X-Resource'] = 'members';
                            return $response;
                        }],
                    ),
                );
                $group->whereRouteParameter(
                    'v2.members.replace',
                    'member_key',
                    $value ==> $value === 'desk 1',
                );
                invariant(
                    Vec\map($resource, $route ==> $route->getName()) ===
                        vec[
                            'v2.members.index',
                            'v2.members.create',
                            'v2.members.store',
                            'v2.members.show',
                            'v2.members.edit',
                            'v2.members.replace',
                            'v2.members.destroy',
                        ] &&
                        Vec\map($group->getRoutes()->getRoutes(), $route ==> $route->getName()) ===
                            Vec\map($resource, $route ==> $route->getName()) &&
                        $resource[5]->methods() === vec[Method::PUT, Method::PATCH],
                    'Active routes retain canonical action order and one shared update route',
                );
                invariant(
                    $group->url('v2.members.create', dict[]) === '/v2/members/create' &&
                        $group->url('v2.members.show', dict['member_key' => 'desk 1']) ===
                            '/v2/members/desk%201' &&
                        $group->url(
                            'v2.members.replace',
                            dict['member_key' => 'desk 1'],
                        ) ===
                            '/v2/members/desk%201' &&
                        $group->url('v2.members.edit', dict['member_key' => 'desk 1']) ===
                            '/v2/members/desk%201/edit',
                    'Named resource URLs use the group prefix, action name, and renamed parameter',
                );
            },
        );
        $drafts = $router->resource(
            'drafts',
            '/drafts',
            shape(
                'index' => resource_route_action('draft index'),
                'update' => resource_route_action('draft update'),
            ),
            shape(
                'only' => vec['update', 'index', 'show'],
                'except' => vec['show'],
                'names' => 'writing',
                'as' => 'admin',
            ),
        );
        invariant(
            Vec\map($drafts, $route ==> $route->getName()) ===
                vec['admin.writing.index', 'admin.writing.update'] &&
                $router->url('admin.writing.update', dict['id' => '7']) === '/drafts/7',
            'Only and except filter the default order while retaining the configured names',
        );
        $router->apiResource('people', '/people', shape(
            'index' => resource_route_action('people index'),
            'store' => resource_route_action('people store'),
            'show' => resource_route_action('people show'),
            'update' => resource_route_action('people update'),
            'destroy' => resource_route_action('people destroy'),
        ));
        invariant(
            $router->url('people.update', dict['id' => '3']) === '/people/3',
            'API resource names keep the established id parameter',
        );
        $router->apiResource(
            'custom-people',
            '/custom-people',
            shape(
                'show' => resource_route_action('custom show', 'person'),
            ),
            shape(
                'only' => vec['show'],
                'names' => dict['show' => 'profiles.read'],
                'parameters' => dict['custom-people' => 'person'],
            ),
        );
        invariant(
            $router->url('profiles.read', dict['person' => '42']) ===
                '/custom-people/42',
            'API resources accept explicit action, name, and parameter options',
        );
        $multi = $router->match(
            vec[Method::POST, Method::GET],
            '/multi',
            resource_route_action('multi'),
        )
            ->name('multi');
        invariant(
            $multi->methods() === vec[Method::POST, Method::GET, Method::HEAD] &&
                $router->url('multi', dict[]) === '/multi',
            'A multi-verb route appends HEAD once and exposes one name',
        );
    })
        ->create();

    foreach (
        vec[
            tuple('GET', '/v2/members', 'index'),
            tuple('GET', '/v2/members/create', 'create'),
            tuple('POST', '/v2/members', 'store'),
            tuple('GET', '/v2/members/desk%201', 'show:desk 1'),
            tuple('GET', '/v2/members/desk%201/edit', 'edit:desk 1'),
            tuple('DELETE', '/v2/members/desk%201', 'destroy:desk 1'),
        ] as list($method, $path, $expected)
    ) {
        $response = await $app->handle(new Request($method, $path));
        invariant(
            $response->status === 200 &&
                $response->body === $expected &&
                ($response->headers['X-Group'] ?? '') === 'v2' &&
                ($response->headers['X-Resource'] ?? '') === 'members',
            'Resource action %s %s retains both middleware layers',
            $method,
            $path,
        );
    }
    foreach (vec['PUT', 'PATCH'] as $method) {
        $response =
            await $app->handle(new Request($method, '/v2/members/desk%201'));
        $blocked =
            await $app->handle(new Request($method, '/v2/members/wrong'));
        invariant(
            $response->body === 'update:desk 1' &&
                ($response->headers['X-Route-Name'] ?? '') ===
                    'v2.members.replace' &&
                ($response->headers['X-Route-Methods'] ?? '') ===
                    'PUT, PATCH' &&
                $blocked->status === 405,
            'Both update verbs dispatch and constrain the same named route',
        );
    }
    $withoutShow = await $app->handle(new Request('GET', '/drafts/7'));
    $withUpdate = await $app->handle(new Request('PATCH', '/drafts/7'));
    $legacy = await $app->handle(new Request('PATCH', '/people/3'));
    $noCreate = await $app->handle(new Request('GET', '/people/create'));
    $noEdit = await $app->handle(new Request('GET', '/people/3/edit'));
    $multi = await $app->handle(new Request('POST', '/multi'));
    $custom = await $app->handle(new Request('GET', '/custom-people/42'));
    invariant(
        $withoutShow->status === 405 &&
            $withUpdate->body === 'draft update:7' &&
            $legacy->body === 'people update:3' &&
            $noCreate->body === 'people show:create' &&
            $noEdit->status === 404 &&
            $multi->body === 'multi' &&
            $custom->body === 'custom show:42',
        'Filtered resource actions and the API resource retain their dispatch behavior',
    );
    await singleton_resource_routes();
    await inferred_singleton_routes();
    await inferred_collection_resource_routes();
    await pending_resource_routes();
    pending_resource_rollbacks();
    await shallow_resource_routes();
    await resource_route_constraints();
    await controller_resource_routes();
    await controller_groups();
    await invokable_controller_routes();
    await bulk_resource_routes();
    echo "Typed resource and singleton routes passed\n";
}
