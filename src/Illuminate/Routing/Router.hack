namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\Exceptions\HttpResponseException;
use type Illuminate\Pipeline\Pipeline;
use type Illuminate\Validation\ValidationException;
use type Hacklar\{
    ControllerActions,
    HttpMiddlewareStack,
    MiddlewareReference,
    RouteDomain,
};

case type RouteMethods = \Hacklar\Method | vec<\Hacklar\Method>;
case type RouteHandlerInput = RouteHandler | string;
type RouterRegistration = shape(
    'method' => \Hacklar\Method,
    'route' => Route,
    'model' => bool,
);

type ValidationRedirectRenderer = (function(
    \Illuminate\Http\Request,
    ValidationException,
): Awaitable<?\Illuminate\Http\Response>);

// The events the router dispatches to the dispatcher it is constructed
// with; RouteMatched has its own listeners, registered with matched().
case type RouterEvent = Events\Routing
    | Events\PreparingResponse
    | Events\ResponsePrepared;

final class Router {
    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?\Illuminate\Events\Dispatcher<RouterEvent> $events = null,
    ) {}

    private ?\Illuminate\Events\Dispatcher<Events\RouteMatched> $matchedEvents =
        null;
    const vec<string> API_RESOURCE_ACTIONS =
        vec['index', 'store', 'show', 'update', 'destroy'];
    const vec<string> API_SINGLETON_ACTIONS =
        vec['store', 'show', 'update', 'destroy'];

    private dict<string, RouterRegistration> $registration = dict[];
    private dict<string, RouterRegistration> $domainRegistration = dict[];
    private dict<string, dict<string, (function(string): bool)>> $constraints =
        dict[];
    private dict<string, Route> $names = dict[];
    private dict<string, Route> $fallbacks = dict[];
    private dict<string, \HackCompat\MiddlewareEntry> $middleware = dict[];
    private dict<string, vec<RouteMiddleware>> $middlewareGroups = dict[];

    private vec<RouteMiddleware> $middlewarePriority = vec[];
    private vec<(MiddlewarePriorityEdit, bool)> $middlewarePriorityEdits =
        vec[];

    private RouteGroupAttributes $group = shape();
    private dict<string, (function(string): bool)> $patterns = dict[];
    private ?Route $current = null;
    private ?\Illuminate\Http\Request $currentRequest = null;
    private ?vec<(function(): void)> $pendingResourceRollbacks = null;
    private dict<string, RouteBinder> $binders = dict[];

    public function loadRoutes((function(Router): void) $routes): void {
        $previous = clone $this;
        $this->pendingResourceRollbacks ??= vec[];
        try {
            $routes($this);
        } catch (\Throwable $error) {
            $this->registration = $previous->registration;
            $this->domainRegistration = $previous->domainRegistration;
            $this->constraints = $previous->constraints;
            $this->names = $previous->names;
            $this->fallbacks = $previous->fallbacks;
            $this->middleware = $previous->middleware;
            $this->middlewareGroups = $previous->middlewareGroups;
            $this->middlewarePriority = $previous->middlewarePriority;
            $this->middlewarePriorityEdits = $previous->middlewarePriorityEdits;
            $rollbacks = Vec\drop(
                $this->pendingResourceRollbacks,
                C\count($previous->pendingResourceRollbacks ?? vec[]),
            );
            $this->pendingResourceRollbacks =
                $previous->pendingResourceRollbacks;
            foreach (Vec\reverse($rollbacks) as $rollback)
                $rollback();
            throw $error;
        } finally {
            if ($previous->pendingResourceRollbacks is null)
                $this->pendingResourceRollbacks = null;
        }
    }

    public function group(
        string $prefix,
        string $namePrefix,
        vec<RouteMiddleware> $middleware,
        (function(\Illuminate\Routing\Router): void) $register,
    ): void {
        invariant(
            $prefix === '' ||
                (Str\starts_with($prefix, '/') && !Str\ends_with($prefix, '/')),
            'Invalid group prefix',
        );
        $this->groupWith(
            shape(
                'prefix' => $prefix,
                'as' => $namePrefix,
                'middleware' => $middleware,
            ),
            $register,
        );
    }

    public function groupWith(
        RouteGroupAttributes $attributes,
        (function(Router): void) $register,
    ): void {
        $previous = $this->group;
        $this->group = RouteGroup::merge($attributes, $previous);
        try {
            $register($this);
        } finally {
            $this->group = $previous;
        }
    }

    public function controller(
        ControllerActions $actions,
        (function(Router): void) $register,
    ): void {
        $this->groupWith(shape('controller' => $actions), $register);
    }

    public function getMiddleware(): dict<string, \HackCompat\MiddlewareEntry> {
        return $this->middleware;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Alias registration supports fluent route configuration. */
    public function aliasMiddleware(string $name, \HackCompat\MiddlewareEntry $class): this {
        $this->middleware[$name] = $class;
        return $this;
    }

    public function hasMiddlewareGroup(string $name): bool {
        return C\contains_key($this->middlewareGroups, $name);
    }

    public function getMiddlewareGroups(): dict<string, vec<RouteMiddleware>> {
        return $this->middlewareGroups;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Group registration supports fluent route configuration. */
    public function middlewareGroup(string $name, vec<RouteMiddleware> $middleware): this {
        $this->middlewareGroups[$name] = $middleware;
        return $this;
    }

    // Adds the middleware to the front of the group unless it is there.
    public function prependMiddlewareToGroup(
        string $group,
        RouteMiddleware $middleware,
    ): this {
        $entries = $this->middlewareGroups[$group] ?? vec[];
        if (!self::containsMiddleware($entries, $middleware))
            $this->middlewareGroups[$group] =
                Vec\concat(vec[$middleware], $entries);
        return $this;
    }

    public function pushMiddlewareToGroup(
        string $group,
        RouteMiddleware $middleware,
    ): this {
        $entries = $this->middlewareGroups[$group] ?? vec[];
        if (!self::containsMiddleware($entries, $middleware)) {
            $entries[] = $middleware;
            $this->middlewareGroups[$group] = $entries;
        }
        return $this;
    }

    public function removeMiddlewareFromGroup(
        string $group,
        RouteMiddleware $middleware,
    ): this {
        $entries = $this->middlewareGroups[$group] ?? null;
        if ($entries is nonnull)
            $this->middlewareGroups[$group] = Vec\filter(
                $entries,
                $entry ==> !self::sameMiddleware($entry, $middleware),
            );
        return $this;
    }

    public function flushMiddlewareGroups(): this {
        $this->middlewareGroups = dict[];
        return $this;
    }

    private static function containsMiddleware(
        vec<RouteMiddleware> $entries,
        RouteMiddleware $middleware,
    ): bool {
        return C\any(
            $entries,
            $entry ==> self::sameMiddleware($entry, $middleware),
        );
    }

    private static function sameMiddleware(
        RouteMiddleware $a,
        RouteMiddleware $b,
    ): bool {
        if ($a is MiddlewareReference && $b is MiddlewareReference)
            return $a->isGroup() === $b->isGroup() && $a->name() === $b->name();
        /* HAKANA_IGNORE[StrictObjectEquality] Middleware instances compare by identity. */
        return $a === $b;
    }

    // A constraint on every route parameter with this name; route and
    // named-route constraints take precedence.
    public function pattern(
        string $key,
        (function(string): bool) $allows,
    ): void {
        $this->patterns[$key] = $allows;
    }

    public function patterns(
        dict<string, (function(string): bool)> $patterns,
    ): void {
        foreach ($patterns as $key => $allows)
            $this->pattern($key, $allows);
    }

    public function getPatterns(): dict<string, (function(string): bool)> {
        return $this->patterns;
    }

    public function hasGroupStack(): bool {
        return !C\is_empty(Shapes::toDict($this->group));
    }

    // The merged attributes of the enclosing groups; Laravel keeps a stack
    // whose last entry holds the same merge.
    public function getGroupStack(): vec<RouteGroupAttributes> {
        return $this->hasGroupStack() ? vec[$this->group] : vec[];
    }

    public function getLastGroupPrefix(): string {
        return $this->group['prefix'] ?? '';
    }

    public function prefix(
        string $prefix,
        (function(Router): void) $register,
    ): void {
        $this->groupWith(shape('prefix' => $prefix), $register);
    }

    // The base priority list, before priority edits are applied.
    public function getMiddlewarePriority(): vec<RouteMiddleware> {
        return $this->middlewarePriority;
    }

    public function configureMiddlewarePriority(
        vec<RouteMiddleware> $priority,
        vec<MiddlewarePriorityEdit> $appends,
        vec<MiddlewarePriorityEdit> $prepends,
    ): void {
        if (!C\is_empty($priority)) {
            $this->middlewarePriority = $priority;
            $this->middlewarePriorityEdits = vec[];
        }
        foreach ($appends as $edit)
            $this->middlewarePriorityEdits[] = tuple($edit, true);
        foreach ($prepends as $edit)
            $this->middlewarePriorityEdits[] = tuple($edit, false);
    }

    private function path(string $path): string {
        $prefix = $this->group['prefix'] ?? '';
        return $prefix !== '' && $path === '/' ? $prefix : $prefix.$path;
    }

    public function resources(
        dict<string, ResourceRegistrationActions> $resources,
        ResourceOptions $options = shape(),
    ): void {
        foreach ($resources as $name => $actions)
            $this->resource($name, null, $actions, $options);
    }

    public function resource(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        return (new ResourceRegistrar($this))->register(
            $name,
            $path,
            $actions,
            $options,
        );
    }

    public function apiResources(
        dict<string, ResourceRegistrationActions> $resources,
        ResourceOptions $options = shape(),
    ): void {
        foreach ($resources as $name => $actions)
            $this->apiResource($name, null, $actions, $options);
    }

    public function apiResource(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): void {
        $options['only'] ??= self::API_RESOURCE_ACTIONS;
        (new ResourceRegistrar($this))->register(
            $name,
            $path,
            $actions,
            $options,
        );
    }

    public function singletons(
        dict<string, ResourceRegistrationActions> $singletons,
        ResourceOptions $options = shape(),
    ): void {
        foreach ($singletons as $name => $actions)
            $this->singleton($name, null, $actions, $options);
    }

    public function singleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        return (new ResourceRegistrar($this))->singleton(
            $name,
            $path,
            $actions,
            $options,
        );
    }

    public function apiSingletons(
        dict<string, ResourceRegistrationActions> $singletons,
        ResourceOptions $options = shape(),
    ): void {
        foreach ($singletons as $name => $actions)
            $this->apiSingleton($name, null, $actions, $options);
    }

    public function apiSingleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        $options['only'] ??= self::API_SINGLETON_ACTIONS;
        return $this->singleton($name, $path, $actions, $options);
    }

    public function pendingResource(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): PendingResourceRegistration {
        return new PendingResourceRegistration(
            $this->captureResourceRegistration(
                $pending ==> $this->resource($name, $path, $actions, $pending),
            ),
            $options,
        );
    }

    public function pendingApiResource(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): PendingResourceRegistration {
        $options['only'] ??= self::API_RESOURCE_ACTIONS;
        return $this->pendingResource($name, $path, $actions, $options);
    }

    public function pendingSingleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): PendingSingletonResourceRegistration {
        return new PendingSingletonResourceRegistration(
            $this->captureResourceRegistration(
                $pending ==> $this->singleton($name, $path, $actions, $pending),
            ),
            $options,
        );
    }

    public function pendingApiSingleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): PendingSingletonResourceRegistration {
        $options['only'] ??= self::API_SINGLETON_ACTIONS;
        return $this->pendingSingleton($name, $path, $actions, $options);
    }

    private function captureResourceRegistration(
        (function(ResourceOptions): vec<Route>) $register,
    ): RegisterPendingResource {
        $group = $this->group;
        return (
            ResourceOptions $options,
            (function(): void) $onRollback,
        ): vec<Route> ==> {
            $previous = $this->group;
            $this->group = $group;
            try {
                $result = new Ref<vec<Route>>(vec[]);
                $this->loadRoutes($_ ==> {
                    $result->value = $register($options);
                });
                if ($this->pendingResourceRollbacks is nonnull)
                    $this->pendingResourceRollbacks[] = $onRollback;
                return $result->value;
            } finally {
                $this->group = $previous;
            }
        };
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Route registration returns its configurable definition. */
    public function named(
        RouteMethods $method,
        string $name,
        string $path,
        RouteHandlerInput $handler,
        vec<RouteMiddleware> $middleware = vec[],
    ): Route {
        return $this->registerRoute(
            $method,
            $this->path($path),
            $handler,
            $middleware,
            $name,
        );
    }

    public function getRouteByName(string $name): Route {
        $route = $this->findRouteByName($name);
        if ($route is nonnull) return $route;
        throw new \OutOfBoundsException('Unknown route '.$name);
    }

    public function findRouteByName(string $name): ?Route {
        $named = $this->names[$name] ?? null;
        if ($named is nonnull) return $named;
        foreach (Vec\reverse($this->getRoutes()) as $route) {
            if ($route->getName() === $name) return $route;
        }
        return null;
    }

    public function getRouteByAction(string $action): Route {
        foreach ($this->getRoutes() as $route) {
            if (
                $route->getControllerClass() is nonnull &&
                $route->getActionName() === $action
            )
                return $route;
        }
        throw new \InvalidArgumentException('Action '.$action.' not defined.');
    }

    public function url(
        string $name,
        dict<string, string> $parameters,
    ): string {
        return self::pathForRoute($this->getRouteByName($name), $parameters);
    }

    public static function pathForRoute(
        Route $route,
        dict<string, string> $parameters,
    ): string {
        $segments = vec[];
        foreach (Str\split($route->uri(), '/') as $part) {
            if (!Str\starts_with($part, '{')) {
                $segments[] = $part;
                continue;
            }
            $tail = self::catchAll($part);
            if ($tail is nonnull) {
                $components = Str\split($parameters[$tail] ?? '', '/');
                invariant(
                    C\every($components, self::validPathComponent<>),
                    'Missing or invalid URL parameter %s',
                    $tail,
                );
                $segments = Vec\concat(
                    $segments,
                    Vec\map($components, \rawurlencode<>),
                );
                continue;
            }
            $optional = Str\ends_with($part, '?}');
            $key = Str\slice($part, 1, Str\length($part) - ($optional ? 3 : 2));
            $value = $parameters[$key] ?? null;
            if ($value is null && $optional) continue;
            invariant(
                $value is nonnull &&
                    $value !== '' &&
                    $value !== '.' &&
                    $value !== '..',
                'Missing or invalid URL parameter %s',
                $key,
            );
            $segments[] = \rawurlencode($value);
        }
        $path = Str\join($segments, '/');
        return $path === '' ? '/' : $path;
    }

    public function where(
        string $route,
        string $parameter,
        (function(string): bool) $allows,
    ): void {
        invariant(
            C\contains(
                $this->getRouteByName($route)->parameterNames(),
                $parameter,
            ),
            'Unknown route parameter',
        );
        $rules = $this->constraints[$route] ?? dict[];
        $rules[$parameter] = $allows;
        $this->constraints[$route] = $rules;
    }

    public function resourceVerbs(
        dict<string, string> $verbs = dict[],
    ): dict<string, string> {
        return ResourceRegistrar::verbs($verbs);
    }

    public function resourceParameters(
        dict<string, string> $parameters = dict[],
    ): void {
        ResourceRegistrar::setParameters($parameters);
    }

    public function tap((function(this): mixed) $callback): this {
        $callback($this);
        return $this;
    }

    public function getRoutes(): vec<Route> {
        $result = vec[];
        $seen = keyset[];
        foreach ($this->registrationGroups() as $registration) {
            foreach ($registration as $entry) {
                $route = $entry['route'];
                $identity = \spl_object_hash($route) as string;
                if (C\contains($seen, $identity)) continue;
                $seen[] = $identity;
                $result[] = $route;
            }
        }
        return Vec\concat($result, $this->orderedFallbacks());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Route registration returns its configurable definition. */
    public function fallback(\HackCompat\Handler $action): Route {
        $uri = RouteUri::parse($this->path('/{fallbackPlaceholder...}'));
        self::validatePath($uri->uri);
        $domain = $this->groupDomain();
        $route = $this->newRoute(
            vec[\Hacklar\Method::GET, \Hacklar\Method::HEAD],
            $uri,
            $action,
            vec[],
            null,
            $domain,
        );
        $this->fallbacks[($route->getDomain() ?? '').$route->uri()] =
            $route->fallback();
        return $route;
    }

    private function registrationGroups(
    ): vec<dict<string, RouterRegistration>> {
        return vec[$this->domainRegistration, $this->registration];
    }

    private function orderedFallbacks(): vec<Route> {
        $domain = vec[];
        $general = vec[];
        foreach ($this->fallbacks as $fallback) {
            if ($fallback->getDomain() is nonnull) $domain[] = $fallback;
            else $general[] = $fallback;
        }
        return Vec\concat($domain, $general);
    }

    private function groupDomain(): ?RouteDomain {
        $pattern = $this->group['domain'] ?? null;
        return $pattern is null ? null : new RouteDomain($pattern);
    }

    private static function catchAll(string $part): ?string {
        return Str\starts_with($part, '{') && Str\ends_with($part, '...}')
            ? Str\slice($part, 1, Str\length($part) - 5)
            : null;
    }

    private static function validPathComponent(string $part): bool {
        return $part !== '' &&
            $part !== '.' &&
            $part !== '..' &&
            !Regex\matches($part, re'#[/\\\\\x00-\x1f\x7f]#');
    }

    private static function matchPath(
        string $pattern,
        string $path,
    ): ?dict<string, string> {
        // Laravel trims slashes from route URIs, so 'foo/{bar}' and
        // '/foo/{bar}' match the same paths.
        $segments = Str\split('/'.Str\trim_left($path, '/'), '/');
        $parts = Str\split('/'.Str\trim_left($pattern, '/'), '/');
        $values = dict[];
        foreach ($parts as $i => $part) {
            $tail = self::catchAll($part);
            if ($tail is nonnull) {
                $components = Vec\map(Vec\drop($segments, $i), \rawurldecode<>);
                if (
                    C\is_empty($components) ||
                    !C\every($components, self::validPathComponent<>)
                )
                    return null;
                $values[$tail] = Str\join($components, '/');
                return $values;
            }
            if (Str\starts_with($part, '{') && Str\ends_with($part, '}')) {
                $optional = Str\ends_with($part, '?}');
                $segment = $segments[$i] ?? '';
                if ($segment === '') {
                    if ($optional) continue;
                    return null;
                }
                $values[Str\slice(
                    $part,
                    1,
                    Str\length($part) - ($optional ? 3 : 2),
                )] = \rawurldecode($segment);
            } else if (($segments[$i] ?? null) !== $part) return null;
        }
        return C\count($segments) > C\count($parts) ? null : $values;
    }
    private static function validatePath(string $path): void {
        $parts = Str\split($path, '/');
        foreach ($parts as $i => $part) {
            $tail = self::catchAll($part);
            if ($tail is nonnull) {
                invariant(
                    $i === C\count($parts) - 1,
                    'Catch-all parameter must be last',
                );
                invariant(
                    Regex\matches($tail, re'/^[A-Za-z_][A-Za-z0-9_-]*$/D'),
                    'Invalid catch-all parameter name',
                );
            }
            if (Str\ends_with($part, '?}'))
                invariant(
                    $i === C\count($parts) - 1,
                    'Optional parameter must be last',
                );
        }
    }

    private function registerRoute(
        RouteMethods $method,
        string $path,
        RouteHandlerInput $handler,
        vec<RouteMiddleware> $middleware = vec[],
        ?string $name = null,
        bool $model = false,
    ): Route {
        $action =
            RouteAction::parse($handler, $this->group['controller'] ?? null);
        $uri = RouteUri::parse($path);
        self::validatePath($uri->uri);
        $expanded = $method is vec<_> ? keyset($method) : keyset[$method];
        invariant(!C\is_empty($expanded), 'A route needs at least one verb');
        if (C\contains($expanded, \Hacklar\Method::GET))
            $expanded[] = \Hacklar\Method::HEAD;
        $methods = vec($expanded);
        $domain = $this->groupDomain();
        $address = ($domain?->pattern() ?? '').$uri->uri;
        $key = $methods[0].' '.$address;
        $previous = $domain is null
            ? ($this->registration[$key]['route'] ?? null)
            : ($this->domainRegistration[$key]['route'] ?? null);
        $route = $this->newRoute(
            $methods,
            $uri,
            $action,
            $middleware,
            $name is null ? $previous?->getName() : null,
            $domain,
        );
        if ($name is nonnull) $route = $route->name($name);
        foreach ($methods as $verb) {
            $entry = shape(
                'method' => $verb,
                'route' => $route,
                'model' => $model,
            );
            $key = $verb.' '.$address;
            if ($domain is nonnull) $this->domainRegistration[$key] = $entry;
            else $this->registration[$key] = $entry;
        }
        $name = $route->getName();
        if ($name is nonnull) $this->names[$name] = $route;
        return $route;
    }

    private function newRoute(
        vec<\Hacklar\Method> $methods,
        RouteUri $uri,
        RouteHandler $action,
        vec<RouteMiddleware> $middleware,
        ?string $name,
        ?RouteDomain $domain,
    ): Route {
        return (
            new Route(
                $methods,
                $uri,
                $action,
                Vec\concat($this->group['middleware'] ?? vec[], $middleware),
                $this->group['as'] ?? '',
                $name,
                $domain,
            )
        )->where($this->group['where'] ?? dict[])
            ->withGroupPrefix($this->group['prefix'] ?? '')
            ->setMetadata($this->group['metadata'] ?? dict[])
            ->setRouter($this);
    }

    public function addRoute(
        RouteMethods $methods,
        string $uri,
        RouteHandlerInput $action,
    ): Route {
        return $this->registerRoute($methods, $this->path($uri), $action);
    }

    public function match(
        vec<\Hacklar\Method> $methods,
        string $uri,
        RouteHandlerInput $action,
    ): Route {
        return $this->addRoute($methods, $uri, $action);
    }

    public function get(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(\Hacklar\Method::GET, $uri, $action);
    }

    public function post(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(\Hacklar\Method::POST, $uri, $action);
    }

    public function put(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(\Hacklar\Method::PUT, $uri, $action);
    }

    public function patch(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(\Hacklar\Method::PATCH, $uri, $action);
    }

    public function delete(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(\Hacklar\Method::DELETE, $uri, $action);
    }

    public function options(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(\Hacklar\Method::OPTIONS, $uri, $action);
    }

    public function any(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(
            vec[
                \Hacklar\Method::GET,
                \Hacklar\Method::HEAD,
                \Hacklar\Method::POST,
                \Hacklar\Method::PUT,
                \Hacklar\Method::PATCH,
                \Hacklar\Method::DELETE,
                \Hacklar\Method::OPTIONS,
            ],
            $uri,
            $action,
        );
    }

    // Routes to RedirectController, as Laravel does; the destination and
    // status are passed to it rather than set as route defaults.
    public function redirect(
        string $uri,
        string $destination,
        int $status = 302,
    ): Route {
        return $this->any(
            $uri,
            async $request ==> (new RedirectController())
                ->redirect($request, $destination, $status),
        );
    }

    public function permanentRedirect(string $uri, string $destination): Route {
        return $this->redirect($uri, $destination, 301);
    }

    public function has(string ...$names): bool {
        return !C\is_empty($names) &&
            C\every($names, $name ==> $this->findRouteByName($name) is nonnull);
    }

    public function current(): ?Route {
        return $this->current;
    }

    public function getCurrentRoute(): ?Route {
        return $this->current;
    }

    public function getCurrentRequest(): ?\Illuminate\Http\Request {
        return $this->currentRequest;
    }

    public function currentRouteName(): ?string {
        return $this->current?->getName();
    }

    public function currentRouteNamed(string ...$patterns): bool {
        $request = $this->currentRequest;
        return $request is nonnull && $request->routeIs(...$patterns);
    }

    public function is(string ...$patterns): bool {
        return $this->currentRouteNamed(...$patterns);
    }

    public function currentRouteAction(): ?string {
        return $this->current?->getActionName();
    }

    public function currentRouteUses(string $action): bool {
        return $this->currentRouteAction() === $action;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Route registration returns its configurable definition. */
    public function postForm<T>(
        string $path,
        \Illuminate\Foundation\Http\FormRequest<T> $form,
        (function(
            \Illuminate\Http\Request,
            T,
        ): Awaitable<\Illuminate\Http\Response>) $handler,
    ): Route {
        return $this->addRoute(
            \Hacklar\Method::POST,
            $path,
            async $r ==> await $handler($r, await $form->validated($r)),
        )
            ->withPrecognitiveAction(async $r ==> {
                await $form->validateResolved($r);
                return Precognition::success();
            });
    }

    public function getModel<T as nonnull>(
        string $pattern,
        (function(int): Awaitable<?T>) $find,
        (function(
            \Illuminate\Http\Request,
            T,
        ): Awaitable<\Illuminate\Http\Response>) $handler,
    ): Route {
        invariant(
            Str\ends_with($pattern, '/{id}'),
            'A model route must end in /{id}',
        );
        return $this->registerRoute(
            \Hacklar\Method::GET,
            $this->path($pattern),
            async $r ==> {
                $route = $r->route();
                invariant($route is nonnull, 'Missing model route binding');
                $id = $route->parameter('id') as string;
                $model = await $find((int)$id);
                if ($model is null)
                    throw new \Hacklar\HttpError(404, 'Not found');
                $route->setParameter('id', $model);
                return await $handler($r, $model);
            },
            vec[],
            null,
            true,
        );
    }

    private static function methodError(
        string $method,
        vec<string> $methods,
    ): \Illuminate\Http\Response {
        $allowed = keyset($methods);
        if (C\contains($allowed, 'GET')) $allowed[] = 'HEAD';
        if ($method === 'OPTIONS')
            return new \Illuminate\Http\Response(
                '',
                200,
                dict['Allow' => Str\join($allowed, ', ')],
            );
        $r = \Illuminate\Http\Response::json(
            shape('message' => 'Method not allowed'),
            405,
        );
        $r->headers['Allow'] = Str\join($allowed, ', ');
        return $r;
    }

    private function satisfiesConstraints(
        Route $route,
        dict<string, string> $parameters,
    ): bool {
        $rules = Dict\merge(
            $this->patterns,
            $route->wheres,
            $this->constraints[$route->getName() ?? ''] ?? dict[],
        );
        foreach ($rules as $key => $allows) {
            $value = $parameters[$key] ?? null;
            if ($value is nonnull && !$allows($value)) return false;
        }
        return true;
    }

    // Listens for each matched route, as Laravel's RouteMatched listeners do.
    public function matched(
        (function(Events\RouteMatched): Awaitable<void>) $callback,
    ): void {
        $events = $this->matchedEvents;
        if ($events is null) {
            $events = new \Illuminate\Events\Dispatcher<Events\RouteMatched>();
            $this->matchedEvents = $events;
        }
        $events->listen($callback);
    }

    private async function routeMatched(
        Route $route,
        \Illuminate\Http\Request $request,
    ): Awaitable<void> {
        $events = $this->matchedEvents;
        if ($events is nonnull)
            await $events->dispatch(new Events\RouteMatched($route, $request));
    }

    // Replaces each parameter that has an explicit binder with its result.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the route. */
    public async function substituteBindings(Route $route): Awaitable<Route> {
        foreach ($route->parameters() as $key => $value) {
            if (C\contains_key($this->binders, $key) && $value is string) {
                $route->setParameter(
                    $key,
                    await $this->performBinding($key, $value, $route),
                );
            }
        }
        return $route;
    }

    protected function performBinding(
        string $key,
        string $value,
        Route $route,
    ): Awaitable<mixed> {
        $binder = $this->binders[$key];
        return $binder($value, $route);
    }

    public function bind(string $key, RouteBinder $binder): void {
        $this->binders[Str\replace($key, '-', '_')] =
            RouteBinding::forCallback($binder);
    }

    public function model(
        string $key,
        \Hacklar\RouteModelBinding $binding,
        ?(function(string): Awaitable<mixed>) $callback = null,
    ): void {
        $this->bind($key, RouteBinding::forModel($binding, $callback));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getBindingCallback(string $key): ?RouteBinder {
        return $this->binders[Str\replace($key, '-', '_')] ?? null;
    }

    public async function dispatch(
        \Illuminate\Http\Request $request,
        ?ValidationRedirectRenderer $renderValidationRedirect = null,
    ): Awaitable<\Illuminate\Http\Response> {
        await $this->events?->dispatch(new Events\Routing($request));
        $request->setRouteResolver(() ==> null);
        $request->middlewareStack->selectRoute(vec[]);
        $allowed = keyset[];
        $host = RouteDomain::host($request->schemeAndHttpHost());
        foreach ($this->registrationGroups() as $registration) {
            foreach ($registration as $entry) {
                $route = $entry['route'];
                $method = $entry['method'];
                $parameters = $this->matchParameters(
                    $route,
                    $host,
                    $request->path,
                    $request->secure(),
                );
                if ($parameters is null) continue;
                $allowed[] = $method;
                if ($method !== $request->method) continue;
                $bound = (clone $route)->bind($parameters);
                $request->setRouteResolver(() ==> $bound);
                if ($entry['model']) {
                    $id = \filter_var(
                        $parameters['id'] ?? '',
                        \FILTER_VALIDATE_INT,
                    );
                    if (!($id is int))
                        throw new \Hacklar\HttpError(404, 'Not found');
                    $bound->setParameter('id', (string)$id);
                }
                await $this->routeMatched($bound, $request);
                return await $this->runRouteWithinStack(
                    $bound,
                    $request,
                    $renderValidationRedirect,
                );
            }
        }
        if (C\contains(keyset['GET', 'HEAD'], $request->method)) {
            foreach ($this->orderedFallbacks() as $fallback) {
                $parameters = $this->matchParameters(
                    $fallback,
                    $host,
                    $request->path,
                    $request->secure(),
                );
                if ($parameters is null) continue;
                $bound = (clone $fallback)->bind($parameters);
                $routed = $request->setRouteResolver(() ==> $bound);
                await $this->routeMatched($bound, $routed);
                return await $this->runRouteWithinStack(
                    $bound,
                    $routed,
                    $renderValidationRedirect,
                );
            }
        }
        if (!C\is_empty($allowed))
            return self::methodError($request->method, vec($allowed));
        throw new \Hacklar\HttpError(404, 'Not found');
    }

    private function matchParameters(
        Route $route,
        string $host,
        string $path,
        bool $secure,
    ): ?dict<string, string> {
        if (!$route->matchesScheme($secure)) return null;
        $domain = $route->matchDomain($host);
        if ($domain is null) return null;
        $parameters = $route->isFallback &&
            Str\ends_with($route->uri(), '/{fallbackPlaceholder...}')
            ? self::matchFallbackPath($route->uri(), $path)
            : self::matchPath($route->uri(), $path);
        if ($parameters is null) return null;
        $bound = Dict\merge($domain, $parameters);
        return $this->satisfiesConstraints($route, $bound) ? $bound : null;
    }

    private static function matchFallbackPath(
        string $pattern,
        string $path,
    ): ?dict<string, string> {
        $prefix = Str\strip_suffix($pattern, '/{fallbackPlaceholder...}');
        if ($prefix === '') {
            return dict[
                'fallbackPlaceholder' =>
                    \rawurldecode(Str\strip_prefix($path, '/')),
            ];
        }
        // A grouped fallback applies to its prefix with or without a remaining path.
        $parameters = self::matchPath($prefix, Str\trim_right($path, '/'));
        if ($parameters is null) return self::matchPath($pattern, $path);
        $parameters['fallbackPlaceholder'] = '';
        return $parameters;
    }

    public function gatherRouteMiddleware(
        Route $route,
    ): vec<\HackCompat\MiddlewareEntry> {
        return $this->resolveMiddleware(
            $route->gatherMiddleware(),
            $route->excludedMiddleware(),
        );
    }

    public static function uniqueMiddleware(
        vec<RouteMiddleware> $middleware,
    ): vec<RouteMiddleware> {
        $references = keyset[];
        $unique = vec[];
        foreach ($middleware as $entry) {
            if ($entry is MiddlewareReference) {
                $key = ($entry->isGroup() ? 'group:' : 'alias:').$entry->name();
                if (C\contains($references, $key)) continue;
                $references[] = $key;
            } else if (C\contains($unique, $entry)) {
                continue;
            }
            $unique[] = $entry;
        }
        return $unique;
    }

    public function resolveMiddleware(
        vec<RouteMiddleware> $middleware,
        vec<RouteMiddleware> $excluded = vec[],
    ): vec<\HackCompat\MiddlewareEntry> {
        $excludedMiddleware = $this->resolveMiddlewareEntries($excluded);
        $resolved = $this->resolveMiddlewareEntries($middleware);
        if (!C\is_empty($excludedMiddleware)) {
            $resolved = Vec\filter(
                $resolved,
                $handler ==> !C\contains($excludedMiddleware, $handler),
            );
        }
        return $this->sortMiddleware($resolved);
    }

    protected function sortMiddleware(
        vec<\HackCompat\MiddlewareEntry> $middlewares,
    ): vec<\HackCompat\MiddlewareEntry> {
        if (C\is_empty($middlewares)) return $middlewares;
        // As in Laravel, sorting also drops repeated middleware.
        $priority = $this->resolveMiddlewareEntries($this->middlewarePriority);
        foreach ($this->middlewarePriorityEdits as list($edit, $after)) {
            $priority =
                $this->insertMiddlewarePriority($priority, $edit, $after);
        }
        return vec((new SortedMiddleware($priority, $middlewares))->all());
    }

    private function insertMiddlewarePriority(
        vec<\HackCompat\MiddlewareEntry> $priority,
        MiddlewarePriorityEdit $edit,
        bool $after,
    ): vec<\HackCompat\MiddlewareEntry> {
        $added = vec[];
        foreach (
            $this->resolveMiddlewareEntries(vec[$edit['middleware']]) as
                $handler
        ) {
            if (
                !C\contains($priority, $handler) &&
                !C\contains($added, $handler)
            )
                $added[] = $handler;
        }
        if (C\is_empty($added)) return $priority;

        $position = null;
        foreach ($this->resolveMiddlewareEntries($edit['anchors']) as $anchor) {
            $index = C\find_key($priority, $existing ==> $existing === $anchor);
            if ($index is null) continue;
            $candidate = $after ? $index + 1 : $index;
            if (
                $position is null ||
                ($after ? $candidate > $position : $candidate < $position)
            )
                $position = $candidate;
        }
        return $position is null
            ? Vec\concat($priority, $added)
            : Vec\concat(
                Vec\take($priority, $position),
                $added,
                Vec\drop($priority, $position),
            );
    }

    private function resolveMiddlewareEntries(
        vec<RouteMiddleware> $middleware,
    ): vec<\HackCompat\MiddlewareEntry> {
        $resolved = vec[];
        foreach ($middleware as $entry) {
            foreach (
                MiddlewareNameResolver::resolve(
                    $entry,
                    $this->getMiddleware(),
                    $this->getMiddlewareGroups(),
                ) as $handler
            )
                $resolved[] = $handler;
        }
        return $resolved;
    }

    // Laravel converts the route's return value to a response here; route
    // actions already return responses, so only the events remain.
    public async function prepareResponse(
        \Illuminate\Http\Request $request,
        \Illuminate\Http\Response $response,
    ): Awaitable<\Illuminate\Http\Response> {
        $events = $this->events;
        if ($events is null) return $response;
        await $events->dispatch(
            new Events\PreparingResponse($request, $response),
        );
        await $events->dispatch(
            new Events\ResponsePrepared($request, $response),
        );
        return $response;
    }

    protected function runRouteWithinStack(
        Route $route,
        \Illuminate\Http\Request $request,
        ?ValidationRedirectRenderer $renderValidationRedirect,
    ): Awaitable<\Illuminate\Http\Response> {
        $this->current = $route;
        $this->currentRequest = $request;
        $destination = async (
            \Illuminate\Http\Request $r,
        ): Awaitable<\Illuminate\Http\Response> ==> {
            try {
                return await $this->prepareResponse($r, await $route->run($r));
            } catch (HttpResponseException $error) {
                if ($r->isPrecognitive()) return $error->getResponse();
                throw $error;
            } catch (ValidationException $error) {
                if ($renderValidationRedirect is nonnull) {
                    $response = await $renderValidationRedirect($r, $error);
                    if ($response is nonnull) return $response;
                }
                throw $error;
            }
        };
        $middleware = $request->middlewareStack->isDisabled()
            ? vec[]
            : $this->gatherRouteMiddleware($route);
        $request->middlewareStack->selectRoute($middleware);
        return (
            new Pipeline<\Illuminate\Http\Request, \Illuminate\Http\Response>()
        )
            ->send($request)
            ->through(HttpMiddlewareStack::handlers($middleware))
            ->then($destination);
    }
}
