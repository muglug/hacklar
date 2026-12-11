namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
use type HH\Lib\Ref;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Middleware\ValidateSignature;
use type Illuminate\Routing\{
    PendingResourceRegistration,
    RouteGroup,
    Router,
    UrlGenerator,
};
use type Hacklar\{Method, MiddlewareReference, RouteRows};

function domain_request(
    string $host,
    string $path,
    string $method = 'GET',
    string $query = '',
): Request {
    $request = new Request($method, $path, '', dict['Host' => $host]);
    $request->scheme = 'https';
    $request->rawQuery = $query;
    return $request;
}

async function grouped_routes(): Awaitable<void> {
    $urls =
        new UrlGenerator('https://app.example.net:8443', 'route-group-secret');
    $middleware = async (Request $request, \HackCompat\Handler $next) ==> {
        $response = await $next($request);
        $response->headers['X-Route-Group'] = 'tenant';
        return $response;
    };
    (new \Illuminate\Foundation\Configuration\Middleware())
        ->validateSignatures(vec['utm_source'])
        ->validateSignatures();
    $app = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $signatures = new ValidateSignature($urls);
            $router->aliasMiddleware('signed', $signatures->absolute());
            $router->aliasMiddleware('signed-relative', $signatures->relative(keyset['utm_campaign']));
            $router->named(
                Method::GET,
                'portable',
                '/portable',
                async $_ ==> new Response('portable', 200),
                vec[MiddlewareReference::alias('signed-relative')],
            );
            $router->named(
                Method::GET,
                'public.report',
                '/v1/reports/2026',
                async $_ ==> new Response('public', 200),
            );
            $pending = new Ref<?PendingResourceRegistration>(null);
            $router->group(
                shape(
                    'prefix' => '/v1/',
                    'as' => 'tenant.',
                    'domain' => 'api-{tenant:slug}.example.net',
                    'middleware' => vec[$middleware],
                    'where' => dict[
                        'tenant' => $value ==> $value !== 'blocked',
                        'year' => $value ==> $value === 'never',
                    ],
                    'metadata' => dict[
                        'permissions' => dict['read' => true, 'write' => false],
                        'tags' => vec['outer', 'common'],
                        'reset' => dict['outer' => true],
                    ],
                ),
                $outer ==> {
                    $outer->group(
                        shape(
                            'prefix' => 'reports',
                            'as' => 'reports.',
                            'where' => dict['year' => $value ==> $value === '2026'],
                            'metadata' => dict[
                                'permissions' => dict['write' => true],
                                'tags' => vec['inner'],
                                'reset' => null,
                            ],
                        ),
                        $inner ==> {
                            $route = $inner->named(
                                Method::GET,
                                'show',
                                '/{year}',
                                async $request ==> {
                                    $r = $request->route() as nonnull;
                                    invariant(
                                        $r->originalParameters() ===
                                            dict[
                                                'tenant' => 'team',
                                                'year' => '2026',
                                            ] &&
                                            $r->bindingFieldFor('tenant') === 'slug',
                                        'The host parameter is captured before the path parameter',
                                    );
                                    return new Response('tenant report', 200);
                                },
                            )
                                ->metadata(dict[
                                    'permissions' => dict['download' => true],
                                    'tags.0' => 'literal key',
                                ]);
                            invariant(
                                $route->getDomain() === 'api-{tenant}.example.net' &&
                                    $route->parameterNames() === vec['tenant', 'year'] &&
                                    $route->getMetadata('permissions') ===
                                        dict[
                                            'read' => true,
                                            'write' => true,
                                            'download' => true,
                                        ] &&
                                    $route->getMetadata('tags') === vec['inner'] &&
                                    $route->getMetadata('tags.0') === 'literal key' &&
                                    $route->getMetadata('reset', false) is null &&
                                    $route->getMetadata('permissions.missing', 'fallback') === 'fallback',
                                'Group metadata merges dictionaries and replaces lists and nulls',
                            );
                        },
                    );
                    $outer->group(
                        shape('domain' => 'admin.example.net', 'as' => 'admin.'),
                        $admin ==> {
                            $admin->named(
                                Method::GET,
                                'report',
                                '/reports/2026',
                                async $_ ==> new Response('admin', 200),
                            );
                        },
                    );
                    $outer->named(
                        Method::GET,
                        'signed',
                        '/signed/{item}',
                        async $_ ==> new Response('signed', 200),
                        vec[MiddlewareReference::alias('signed')],
                    );
                    $outer->group(
                        shape('prefix' => 'offline'),
                        $offline ==> {
                            $offline->fallback(async $request ==> {
                                $route = $request->route() as nonnull;
                                return new Response(
                                    'offline:'.($route->originalParameter('fallbackPlaceholder') ?? ''),
                                    200,
                                );
                            });
                        },
                    );
                    $pending->value = $outer->pendingResource(
                        'widgets',
                        null,
                        shape('index' => async $_ ==> new Response('widgets', 200)),
                    )
                        ->only(vec['index']);
                },
            );
            $registered = ($pending->value as nonnull)->register();
            invariant(
                $registered[0]->getDomain() === 'api-{tenant}.example.net' &&
                    $registered[0]->getMetadata('permissions.read') === true,
                'Delayed resource registration captures all group attributes',
            );
            ($router->getRoutes()->getByName('tenant.reports.show') as nonnull)->where(dict['tenant' => $host ==> $host === 'team']);
            // Laravel's Route::where([...])->group(...): a registrar's
            // constraints apply to every route in the group.
            $router->where(dict['code' => $code ==> $code === '7'])
                ->group($codes ==> {
                    $codes->addRoute(
                        Method::GET,
                        '/codes/{code}',
                        async $_ ==> new Response('code', 200),
                    );
                });

            $router->group(
                shape('domain' => 'jobs.example.net'),
                $jobs ==> {
                    $jobs->addRoute(
                        Method::POST,
                        '/enqueue',
                        async $_ ==> new Response('created', 201),
                    );
                },
            );
        })
        ->withServices($services ==> $services->instance<UrlGenerator>($urls))
        ->create();

    $tenant = await $app->handle(
        domain_request('API-TEAM.EXAMPLE.NET:8443', '/v1/reports/2026'),
    );
    $public = await $app->handle(
        domain_request('public.example.net', '/v1/reports/2026'),
    );
    $blocked = await $app->handle(
        domain_request('api-other.example.net', '/v1/reports/2026'),
    );
    $admin = await $app->handle(
        domain_request('admin.example.net', '/v1/reports/2026'),
    );
    $invalidYear = await $app->handle(
        domain_request('api-team.example.net', '/v1/reports/2025'),
    );
    $widgets = await $app->handle(
        domain_request('api-team.example.net', '/v1/widgets'),
    );
    $offline = await $app->handle(
        domain_request('api-team.example.net', '/v1/offline/nested/path'),
    );
    $offlinePrefix = await $app->handle(
        domain_request('api-team.example.net', '/v1/offline'),
    );
    $options = await $app->handle(
        domain_request('jobs.example.net', '/enqueue', 'OPTIONS'),
    );
    $wrongHost = await $app->handle(
        domain_request('public.example.net', '/enqueue', 'OPTIONS'),
    );
    $allowedCode =
        await $app->handle(domain_request('codes.example.net', '/codes/7'));
    $rejectedCode =
        await $app->handle(domain_request('codes.example.net', '/codes/8'));
    invariant(
        $allowedCode->body === 'code' && $rejectedCode->status === 404,
        'Registrar where constraints apply to the group routes',
    );
    invariant(
        $tenant->body === 'tenant report' &&
            ($tenant->headers['X-Route-Group'] ?? null) === 'tenant' &&
            $public->body === 'public' &&
            ($public->headers['X-Route-Group'] ?? null) is null &&
            $blocked->body === 'public' &&
            $admin->body === 'admin' &&
            $invalidYear->status === 404 &&
            $widgets->body === 'widgets' &&
            $offline->body === 'offline:nested/path' &&
            $offlinePrefix->body === 'offline:' &&
            $options->status === 200 &&
            ($options->headers['Allow'] ?? '') === 'POST' &&
            $wrongHost->status === 404,
        'Host routes take priority, scopes compose, and method discovery respects domains',
    );
    $rows = RouteRows::fromRoutes($app->routes());
    invariant(
        C\any(
            $rows,
            $row ==> ($row['domain'] ?? '') === 'admin.example.net' &&
                $row['name'] === 'tenant.admin.report',
        ) &&
            C\any($rows, $row ==> $row['name'] === 'public.report'),
        'Route listing keeps overlapping paths from different domains',
    );

    $urls->defaults(dict['tenant:slug' => 'TEAM', 'item' => 'report 6']);
    invariant(
        $app->route('tenant.signed') ===
            'https://api-team.example.net:8443/v1/signed/report%206' &&
            $app->route('tenant.signed', dict['item' => 'report 7'], false) ===
                '/v1/signed/report%207',
        'Bound hosts and path parameters resolve their defaults for both URL forms',
    );
    $url = $app->signedRoute(
        'tenant.signed',
        dict['tenant' => 'TEAM', 'item' => 'report 6'],
        2000000000,
        dict['item' => 'search value'],
    );
    list($base, $query) = Str\split($url, '?', 2);
    invariant(
        $base === 'https://api-team.example.net:8443/v1/signed/report%206' &&
            Str\starts_with($query, 'expires=2000000000&item=search%20value&'),
        'Named URLs include the rendered host, configured port, and path',
    );
    $signed = await $app->handle(domain_request(
        'api-team.example.net:8443',
        '/v1/signed/report%206',
        'GET',
        $query.'&utm_source=news',
    ));
    $forged = await $app->handle(domain_request(
        'api-other.example.net:8443',
        '/v1/signed/report%206',
        'GET',
        $query,
    ));
    invariant(
        $signed->body === 'signed' && $forged->status === 403,
        'A valid signed URL cannot be replayed against another tenant host',
    );

    $portableUrl =
        $app->signedRoute('portable', dict[], 2000000000, dict[], false);
    $portableQuery = Str\split($portableUrl, '?', 2)[1];
    $portable = await $app->handle(domain_request(
        'mirror.example.net',
        '/portable',
        'GET',
        $portableQuery.'&utm_source=news&utm_campaign=demo',
    ));
    $absoluteUrl = $app->signedRoute('portable', dict[], 2000000000);
    $rejected = await $app->handle(domain_request(
        'app.example.net:8443',
        '/portable',
        'GET',
        Str\split($absoluteUrl, '?', 2)[1],
    ));
    invariant(
        $portable->body === 'portable' && $rejected->status === 403,
        'Relative middleware applies declared ignores and requires a relative signature',
    );
    $relative = domain_request(
        'mirror.example.net',
        '/portable',
        'GET',
        $portableQuery,
    );
    $tracked = domain_request(
        'mirror.example.net',
        '/portable',
        'GET',
        $portableQuery.'&utm_source=news',
    );
    $absolute = domain_request(
        'app.example.net:8443',
        '/portable',
        'GET',
        Str\split($absoluteUrl, '?', 2)[1].'&utm_source=news',
    );
    invariant(
        $relative->hasValidRelativeSignature($urls) &&
            !$relative->hasValidSignature($urls) &&
            !$tracked->hasValidRelativeSignature($urls) &&
            $tracked->hasValidRelativeSignatureWhileIgnoring(
                $urls,
                keyset['utm_source'],
            ) &&
            !$absolute->hasValidSignature($urls, true) &&
            $absolute->hasValidSignatureWhileIgnoring(
                $urls,
                keyset['utm_source'],
                true,
            ),
        'Requests check their own signatures',
    );
}

async function router_patterns_and_middleware_groups(): Awaitable<void> {
    $router = new Router();
    $ok = async $_ ==> new Response('ok', 200);
    $digits = (string $value): bool ==> \ctype_digit($value) === true;
    $router->patterns(dict['id' => $digits]);
    $router->get('/items/{id}', $ok);
    $inside = new Ref(tuple(false, '', 0));
    $router->prefix('/admin')
        ->group($routes ==> {
            $inside->value = tuple(
                $routes->hasGroupStack(),
                $routes->getLastGroupPrefix(),
                \HH\Lib\C\count($routes->getGroupStack()),
            );
            $routes->get('/users/{id}', $ok)->name('admin.user');
        });
    $user = ($router->getRoutes()->getByName('admin.user') as nonnull);
    $matched = new Ref(vec[]);
    $router->matched(async $event ==> {
        $matched->value[] = tuple(
            $event->route->uri(),
            $event->request->route()?->parameter('id'),
        );
    });
    $numeric = await $router->dispatch(new Request('GET', '/items/12'));
    $textStatus = 0;
    try {
        await $router->dispatch(new Request('GET', '/items/abc'));
    } catch (\Hacklar\HttpError $error) {
        $textStatus = $error->status;
    }
    $admin = await $router->dispatch(new Request('GET', '/admin/users/3'));
    $router->fallback($ok);
    $fallback = await $router->dispatch(new Request('GET', '/elsewhere'));
    invariant(
        $numeric->status === 200 &&
            $fallback->status === 200 &&
            $matched->value ===
                vec[
                    tuple('/items/{id}', '12'),
                    tuple('/admin/users/{id}', '3'),
                    tuple('/{fallbackPlaceholder...}', null),
                ] &&
            $textStatus === 404 &&
            $admin->status === 200 &&
            $inside->value === tuple(true, '/admin', 1) &&
            $user->setWheres(dict['id' => $digits])->getPrefix() === '/admin' &&
            (
                $router->getRoutes()->getByName('admin.user') as nonnull
            )->wheres ===
                dict['id' => $digits] &&
            !$router->hasGroupStack() &&
            $router->getGroupStack() === vec[] &&
            \HH\Lib\C\contains_key($router->getPatterns(), 'id'),
        'Global patterns constrain every route; prefixes group routes',
    );
    $auth = \Hacklar\MiddlewareReference::alias('auth');
    $throttle = \Hacklar\MiddlewareReference::alias('throttle');
    $router->middlewareGroup('web', vec[$throttle])
        ->pushMiddlewareToGroup(
            'web',
            \Hacklar\MiddlewareReference::alias('auth'),
        )
        ->pushMiddlewareToGroup('web', $auth)
        ->prependMiddlewareToGroup(
            'web',
            \Hacklar\MiddlewareReference::alias('csrf'),
        )
        ->prependMiddlewareToGroup('api', $throttle);
    $names = \HH\Lib\Vec\map(
        $router->getMiddlewareGroups()['web'] ?? vec[],
        $entry ==> $entry is \Hacklar\MiddlewareReference ? $entry->name() : '',
    );
    $removed = \HH\Lib\C\count(
        $router->removeMiddlewareFromGroup('web', $throttle)
            ->getMiddlewareGroups()['web'] ??
            vec[],
    );
    $router->flushMiddlewareGroups()->middlewareGroup('fresh', vec[]);
    invariant(
        $names === vec['csrf', 'throttle', 'auth'] &&
            $removed === 2 &&
            !$router->hasMiddlewareGroup('web') &&
            $router->hasMiddlewareGroup('fresh'),
        'Middleware groups can be edited without duplicates',
    );
}

async function route_scheme_constraints(): Awaitable<void> {
    $router = new Router();
    $ok = async $_ ==> new Response('ok', 200);
    $secure = $router->get('/secure', $ok)->requireHttps();
    $plain = $router->get('/plain', $ok)->requireHttp();
    $either = $router->get('/either', $ok);
    $fallback = $router->fallback(async $_ ==> new Response('fallback', 203))
        ->setFallback(false)
        ->setFallback(true);
    $http = (string $path) ==> new Request('GET', $path);
    $https = (string $path) ==> {
        $request = new Request('GET', $path);
        $request->scheme = 'https';
        return $request;
    };
    $secureOverHttps = await $router->dispatch($https('/secure'));
    $plainOverHttp = await $router->dispatch($http('/plain'));
    $plainOverHttps = await $router->dispatch($https('/plain'));
    $eitherOverHttps = await $router->dispatch($https('/either'));
    invariant(
        $secure->secure() &&
            $secure->httpsOnly() &&
            $plain->httpOnly() &&
            !$plain->secure() &&
            !$either->httpOnly() &&
            !$either->secure() &&
            $either->matchesScheme(true) &&
            $fallback->isFallback &&
            $secureOverHttps->status === 200 &&
            $plainOverHttp->status === 200 &&
            $plainOverHttps->status === 203 &&
            $eitherOverHttps->status === 200,
        'Scheme constraints select routes; unmatched requests reach the fallback',
    );
    $none = new Router();
    $none->get('/secure', $ok)->requireHttps();
    $missing = false;
    try {
        await $none->dispatch($http('/secure'));
    } catch (\Hacklar\HttpError $_) {
        $missing = true;
    }
    invariant($missing, 'An HTTPS-only route ignores plain HTTP requests');
}

async function router_verbs_and_current_route(): Awaitable<void> {
    $router = new Router();
    $ok = async $_ ==> new Response('ok', 200);
    $post = $router->post('/verbs', $ok);
    $put = $router->put('/verbs', $ok);
    $patch = $router->patch('/verbs', $ok);
    $delete = $router->delete('/verbs', $ok);
    $options = $router->options('/verbs', $ok);
    $any = $router->any('/anything', $ok)->name('anything');
    $router->redirect('/old', '/new');
    $permanentRoute = $router->permanentRedirect('/older', '/newest');
    invariant(
        $post->methods() === vec[Method::POST] &&
            $put->methods() === vec[Method::PUT] &&
            $patch->methods() === vec[Method::PATCH] &&
            $delete->methods() === vec[Method::DELETE] &&
            $options->methods() === vec[Method::OPTIONS] &&
            \HH\Lib\C\count($any->methods()) === 8 &&
            $router->has('anything') &&
            !$router->has('anything', 'missing') &&
            !$router->has() &&
            $permanentRoute->uri() === '/older',
        'Verb helpers register their methods',
    );
    invariant(
        $router->current() is null && $router->getCurrentRequest() is null,
        'No route is current before dispatch',
    );
    $request = new \Illuminate\Http\Request('PATCH', '/anything');
    $response = await $router->dispatch($request);
    invariant(
        $response->body === 'ok' &&
            $router->getCurrentRoute()?->getName() === 'anything' &&
            $router->getCurrentRequest() === $request &&
            $router->currentRouteName() === 'anything' &&
            $router->currentRouteNamed('any*') &&
            $router->is('anything') &&
            !$router->is('verbs') &&
            $router->currentRouteAction() === 'Closure' &&
            $router->currentRouteUses('Closure'),
        'The dispatched route becomes current',
    );
    $moved =
        await $router->dispatch(new \Illuminate\Http\Request('GET', '/old'));
    $permanent =
        await $router->dispatch(new \Illuminate\Http\Request('POST', '/older'));
    invariant(
        $moved->status === 302 &&
            idx($moved->headers, 'Location') === '/new' &&
            $permanent->status === 301 &&
            idx($permanent->headers, 'Location') === '/newest',
        'Redirect routes answer every verb',
    );
}

function route_parameter_helpers(): void {
    $route = (
        new \Illuminate\Routing\Route(
            vec[Method::GET],
            '/posts/{post}/{page?}',
            async $_ ==> new Response('', 200),
            vec[],
            '',
            'posts.show',
        )
    )->defaults('page', '1')
        ->defaults('format', 'html');
    invariant(!$route->hasParameters(), 'An unbound route has no parameters');
    $route->bind(new Request('GET', '/posts/7'));
    invariant(
        $route->hasParameters() &&
            $route->hasParameter('page') &&
            !$route->hasParameter('missing') &&
            $route->parameters() ===
                dict['post' => '7', 'page' => '1', 'format' => 'html'] &&
            $route->originalParameters() === dict['post' => '7'] &&
            $route->getOptionalParameterNames() === vec['page'] &&
            $route->getDefaults() === dict['page' => '1', 'format' => 'html'] &&
            $route->named('posts.*', 'users.*') &&
            !$route->named('users.*') &&
            !$route->isControllerAction(),
        'Defaults fill parameters the URI left out',
    );
    $route->setParameter('format', null);
    $route->forgetParameter('page');
    invariant(
        $route->parametersWithoutNulls() === dict['post' => '7'] &&
            $route->setDefaults(dict[])->getDefaults() === dict[],
        'Parameters can be forgotten and nulls dropped',
    );
}

<<__EntryPoint>>
async function route_groups_tests(): Awaitable<void> {
    $merged = RouteGroup::merge(
        shape('prefix' => '/inner/', 'domain' => 'inner.test'),
        shape('prefix' => '/outer', 'domain' => 'outer.test'),
        false,
    );
    invariant(
        ($merged['prefix'] ?? '') === '/inner/outer' &&
            ($merged['domain'] ?? '') === 'inner.test',
        'Group merge can append the old path prefix and replaces the outer domain',
    );
    $router = new Router();
    $router->named(
        Method::GET,
        'replace',
        '/replace',
        async $_ ==> new Response('old', 200),
    );
    $replacement = $router
        ->get('/replace', async $_ ==> new Response('new', 200))
        ->metadata(dict['version' => 2]);
    invariant(
        $replacement->getName() === 'replace' &&
            (
                $router->getRoutes()->getByName('replace') as nonnull
            )->getMetadata('version') ===
                2,
        'Replacing a named route updates the named lookup',
    );
    await grouped_routes();
    await router_verbs_and_current_route();
    await router_patterns_and_middleware_groups();
    await route_scheme_constraints();
    route_parameter_helpers();
    echo "Typed route groups passed\n";
}
