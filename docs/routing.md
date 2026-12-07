# Routing

## Defining routes

Register a named route with `Router::named`. A path such as `/profiles/{name}` exposes the decoded segment through `Request::$parameters`. The route accepts its own middleware list. Use `Router::url` to generate a path with encoded segments. The request also exposes normalized headers, cookies and scalar query parameters.

Run `route:list` to inspect registered methods, paths and names. Routes support a final optional parameter such as `{page?}`, a final catch-all such as `{path...}` for one or more segments, and named parameter constraints with `where`. GET handlers also answer HEAD. OPTIONS reports the allowed methods. HTML forms can send `_method=PUT`, `PATCH` or `DELETE` in a POST body.

Pass a compiled route-file function to `withRouting(null, shape('web' => App\Routes\web<>))`. The configuration also accepts `api` loaders, an `api_prefix` override, and a `then` callback. API and web files load after providers boot. Early route listing and signed URL generation load pending files as needed.

## Groups and resources

`Router::group` scopes a path prefix, route-name prefix, and middleware to a registration callback. Groups may nest. `Router::resource` registers typed index, create, store, show, edit, update, and destroy handlers for an explicit path. `Router::apiResource` defaults to index, store, show, update, and destroy. Use `only` and `except` for action selection, `names` for route names, and `parameters` to replace the default `id` parameter. PUT and PATCH share the named update route. For example, a group can expose the named route `v1.people.show`.

Use `groupWith(shape(...), $register)` to share path and name prefixes, middleware, a typed controller adapter, a domain, `where` predicates, or metadata. Nested groups append prefixes and middleware, replace the domain or predicates they specify, and recursively merge metadata dictionaries. Metadata lists replace the outer list. Domain groups accept DNS patterns such as `{tenant:slug}.example.com`. Host parameters are available before path parameters, and host-specific routes take precedence over general routes. Signed named URLs use the group domain and require the same host when verified.

Use `singleton()` for a named resource with one instance per URL. It registers show, edit and update. `apiSingleton()` selects show and update by default. Set `creatable` to add creation and deletion actions, or set `destroyable` to add deletion. The API variant skips the HTML creation route. Pass `null` as the path to infer it from a resource name such as `media/accounts.photo`. Supply `dict['accounts' => 'account']` in the `parameters` option to produce `/media/accounts/{account}/photo` and a route named `accounts.photo.show`.

`resource()` and `apiResource()` accept the same inferred path format. Their collection routes use the base path and their member routes append an `id` placeholder. Set the leaf resource's entry in `parameters` to choose a different member placeholder.

`resources()`, `apiResources()`, `singletons()`, and `apiSingletons()` register several resources with shared options. Pass a dict keyed by resource name. Values can be typed controller adapters or action shapes, and each resource derives its path from its name.

Use `pendingResource()`, `pendingApiResource()`, `pendingSingleton()`, or `pendingApiSingleton()` to configure routes before publishing them. Chain action selection, route names, parameter names, middleware, exclusions, and `where()` predicates, then call `register()` to receive the routes. Pending registration retains the group where it was created. Repeated calls return the same routes, and a failed route load can be retried.

For an inferred nested collection resource, `shallow()` keeps collection actions beneath the parent and moves show, edit, update, and destroy to the leaf resource path. The enclosing group and slash prefixes still apply. For example, `teams.members` can keep `teams.members.index` and expose `members.show` at `/members/{id}`. Set `shallow` to `true` in the immediate registration options for the same behavior.

## Middleware

Use `withMiddlewareConfiguration()` to prepend, append, replace or remove global middleware. Pass the original middleware when replacing or removing an entry. Use `withMiddleware()` to add one middleware directly.

Implement `Hacklar\TerminableMiddleware` when middleware needs to run after the response is sent. The kernel calls `terminate($request, $response)` on the selected route middleware first and then on the global stack. Both phases use the same middleware instances and request context.

Register route middleware names with `alias()` and `group()` in `withMiddlewareConfiguration()`. Add `Hacklar\MiddlewareReference::alias('name')` or `::group('name')` to a route’s `middleware()` list. Groups can contain callables and other named groups.

Use `priority()` in the middleware configuration to order route middleware across groups and individual routes. `prependToPriorityList()` and `appendToPriorityList()` position entries relative to existing priorities. The router orders the resolved callables after applying route exclusions.

## Controllers

Register a resource controller with `Hacklar\ResourceController::forType<TController>()`. Pass the application container and typed adapters keyed by `Hacklar\ResourceAction`. An adapter receives the resolved controller and the request, so it can pass bound models to a typed controller method. Register the controller's constructor dependencies through the container. The controller is resolved when its action runs. Optional per-action controller middleware uses the same aliases, groups, exclusions, and priority as route middleware. `route:list` includes the controller's `Class@action` for controller routes.

Use `Hacklar\ControllerActions::forType<TController>()` to define named adapters for ordinary routes. Pass the adapters to `$router->controller($actions, $register)`. Within the callback, `get()`, `match()`, `addRoute()`, and `named()` can reference a registered action by name. Controller groups compose with route groups, and closures inside them remain ordinary handlers.

For a single-action controller, implement `Hacklar\InvokableController::invoke(Request)` and pass `RouteAction::makeInvokable<TController>($container)` as the route handler. Hacklar resolves the controller from the container after middleware and route binding. Route listings use Laravel's `Class@__invoke` action name. Use `makeInvokableWithMiddleware<TController>()` for controllers that also implement `HasMiddleware`.

A controller can implement `Illuminate\Routing\Controllers\HasMiddleware` to declare middleware statically. Use `forTypeWithMiddleware<TController>()` on `ControllerActions` or `ResourceController` to check the declaration at registration. Return middleware callables, named references, or `Controllers\Middleware` entries filtered by `only()` and `except()`. Laravel-style action filters apply before alias resolution.

## Route model binding

Use `bindModels()` on a route or pending resource to associate URL parameters with typed `Hacklar\RouteModelBinding` callbacks. Use `forModel<User>()` for a standalone lookup and `forChild<User, Post>()` to supply both a standalone lookup and one that receives the resolved parent. Declare a custom key with `{post:slug}` or a final optional key with `{post:slug?}`. Route listings and named URLs use the parameter name `post`. You can also configure custom fields through `setBindingFields()` on a route or `scoped()` on a pending resource. The callbacks receive the decoded URL value and optional field name.

A child with a configured field resolves through the immediately preceding bound parent. `scopeBindings()` also enforces the parent lookup for default fields. `withoutScopedBindings()` selects standalone lookups, as do shallow member routes that have no parent placeholder. A scoped lookup requires a child callback. The matched route exposes the resolved values through `parameter()` and preserves decoded URL values through `originalParameter()`. A missing lookup produces a 404 unless `missing()` supplies a response. On a pending resource, that handler applies to show, edit, update, and destroy actions.

Routes and pending registrations offer `whereAlpha()`, `whereAlphaNumeric()`, `whereNumber()`, `whereUuid()`, `whereUlid()`, and `whereIn()`. `whereIn()` checks the supplied scalar or enum values literally. Use `where()` with typed predicates for other checks.

## Generating URLs

Use `Application::route()` or `UrlGenerator::route()` to generate an unsigned named URL. Supply named string parameters, including any extra query values, and pass `false` for the absolute flag to get a path. `UrlGenerator::defaults()` fills omitted route parameters.

`Application::action()` accepts a controller class and method tuple, or a `Class@method` string. It uses the registered route's domain, parameters, and defaults, including when the route has no name. Use `UrlGenerator::to()` for ordinary application paths, `query()` to merge and encode query parameters, and `asset()` for static assets. Set `ASSET_URL` in the example application or set the asset origin with `useAssetOrigin()`. The asset origin can include a CDN path. `current($request)` uses the configured generation origin and `full($request)` uses the effective request URL.

Use `UrlGenerator::signedRoute()` for a signed link and `temporarySignedRoute()` for a deadline. The generator accepts a duration in seconds, a `DateInterval`, or a deadline as `DateTimeImmutable` or `DateTime`. `Application::signedRoute()` takes a Unix timestamp. Attach `ValidateSignature::absolute()` or `relative()` on a middleware instance configured with the same generator. Relative signatures validate the path and query across hosts. The middleware can ignore explicitly named query parameters, while expiry remains signed.

Use `formatHostUsing()` and `formatPathUsing()` to customize generated URLs. Each callback receives the root or path and the route when available. An absolute signed URL must reach the host selected by the formatter for the matching route. Use `resolveMissingNamedRoutesUsing()` for legacy names absent from the route table. To support signed links, the resolver must preserve the supplied expiry and signature query parameters. Use `withKeyResolver()` for a separate generator with dynamic keys. The first key signs new URLs, and all returned keys verify existing links.

## CORS

Set `CORS_ORIGINS` to a comma-separated list of exact trusted browser origins to enable credentialed cross-origin requests in the example. Applications can supply their own allowed origins, methods, and headers with `Application::withCors`. The policy handles preflight requests and adds CORS headers to eligible application error responses.

## Health checks

Set the `health` option in `withRouting()` to register a health endpoint. Listeners on `HttpLifecycleEvents::diagnostics` receive `DiagnosingHealth` on each check. A diagnostic exception produces HTTP 500 and is reported through the application's exception handler. The health path stays accessible during maintenance configured with `withMaintenance()`.

[Back to the documentation index](README.md)
