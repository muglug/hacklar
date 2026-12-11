namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\Exceptions\HttpResponseException;
use type Illuminate\Validation\ValidationException;
use type HackCompat\Http\RoutePath;
use type Hacklar\{
    ControllerActions,
    HttpMiddlewareStack,
    MiddlewareReference,
    RouteDomain,
};

case type RouteMethods = \Hacklar\Method | vec<\Hacklar\Method>;

// Laravel's substituteImplicitBindingsUsing callback: the container, the
// route and the default substitution.
type ImplicitBindingCallback = (function(
    ?\Illuminate\Container\Container,
    Route,
    (function(): Awaitable<void>),
): Awaitable<void>);
case type RouteHandlerInput = RouteHandler | string;

type ValidationRedirectRenderer = (function(
    \Illuminate\Http\Request,
    ValidationException,
): Awaitable<?\Illuminate\Http\Response>);

// The events the router dispatches to the dispatcher it is constructed
// with; RouteMatched has its own listeners, registered with matched().
case type RouterEvent = Events\Routing
    | Events\PreparingResponse
    | Events\ResponsePrepared;

final class Router
    implements
        \Illuminate\Contracts\Routing\BindingRegistrar,
        \Illuminate\Contracts\Routing\Registrar {
    protected RouteCollection $routes;

    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?\Illuminate\Events\Dispatcher<RouterEvent> $events = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?\Illuminate\Container\Container $container = null,
    ) {
        $this->routes = new RouteCollection();
    }

    // The verbs supported by the router.
    const vec<string> VERBS = AbstractRouteCollection::VERBS;

    private ?\Illuminate\Events\Dispatcher<Events\RouteMatched> $matchedEvents =
        null;
    const vec<string> API_RESOURCE_ACTIONS =
        vec['index', 'store', 'show', 'update', 'destroy'];
    const vec<string> API_SINGLETON_ACTIONS =
        vec['store', 'show', 'update', 'destroy'];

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
    private ?ImplicitBindingCallback $implicitBindingCallback = null;
    private dict<string, RouteBinder> $binders = dict[];

    public function loadRoutes((function(Router): void) $routes): void {
        $previous = clone $this;
        $previousRoutes = clone $this->routes;
        $this->pendingResourceRollbacks ??= vec[];
        try {
            $routes($this);
        } catch (\Throwable $error) {
            $this->routes = $previousRoutes;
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

    // Create a route group with shared attributes.
    public function group(
        RouteGroupAttributes $attributes,
        (function(Router): void) $routes,
    ): void {
        $previous = $this->group;
        $this->updateGroupStack($attributes);
        try {
            $routes($this);
        } finally {
            $this->group = $previous;
        }
    }

    // Update the group stack with the given attributes.
    protected function updateGroupStack(
        RouteGroupAttributes $attributes,
    ): void {
        $this->group = $this->hasGroupStack()
            ? $this->mergeWithLastGroup($attributes)
            : RouteGroup::merge($attributes, shape());
    }

    // Merge the given array with the last group stack.
    public function mergeWithLastGroup(
        RouteGroupAttributes $new,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $prependExistingPrefix = true,
    ): RouteGroupAttributes {
        return RouteGroup::merge($new, $this->group, $prependExistingPrefix);
    }

    // The fluent group attributes Laravel's Router forwards to a
    // RouteRegistrar through __call.
    public function controller(
        ControllerReference $controller,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->controller($controller);
    }

    // A controller class's actions, from the container's registry.
    public function controllerActions(string $controller): ControllerActions {
        $container = $this->container;
        if (
            $container is null ||
            !$container->bound<\Hacklar\ControllerActionRegistry>()
        )
            throw new \InvalidArgumentException(
                'Controller ['.
                $controller.
                '] needs a Hacklar\ControllerActionRegistry in the container; generate one with bin/controller-actions.',
            );
        $actions = $container->get<\Hacklar\ControllerActionRegistry>()
            ->actions($container, $controller);
        if ($actions is null)
            throw new \InvalidArgumentException(
                'Controller ['.$controller.'] has no generated actions.',
            );
        return $actions;
    }

    // The where* constraint helpers, which Laravel's Router forwards to a
    // new RouteRegistrar through __call.
    public function whereAlpha(
        RouteConstraintParameters $parameters,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->whereAlpha($parameters);
    }

    public function whereAlphaNumeric(
        RouteConstraintParameters $parameters,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->whereAlphaNumeric($parameters);
    }

    public function whereNumber(
        RouteConstraintParameters $parameters,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->whereNumber($parameters);
    }

    public function whereUlid(
        RouteConstraintParameters $parameters,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->whereUlid($parameters);
    }

    public function whereUuid(
        RouteConstraintParameters $parameters,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->whereUuid($parameters);
    }

    public function whereIn(
        RouteConstraintParameters $parameters,
        vec<arraykey> $values,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->whereIn($parameters, $values);
    }

    // Laravel's can(), which starts a new RouteRegistrar through __call.
    public function can<T>(
        string $ability,
        \Illuminate\Auth\Middleware\Authorize<T> $authorize,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->can($ability, $authorize);
    }

    // Laravel's missing(), which starts a new RouteRegistrar through __call.
    public function missing(MissingRouteModelHandler $missing): RouteRegistrar {
        return (new RouteRegistrar($this))->missing($missing);
    }

    public function prefix(string $prefix): RouteRegistrar {
        return (new RouteRegistrar($this))->prefix($prefix);
    }

    public function middleware(
        RouteMiddlewareList $middleware,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->middleware($middleware);
    }

    public function withoutMiddleware(
        RouteMiddlewareList $middleware,
    ): RouteRegistrar {
        return (new RouteRegistrar($this))->withoutMiddleware($middleware);
    }

    public function name(string $value): RouteRegistrar {
        return (new RouteRegistrar($this))->name($value);
    }

    public function as(string $value): RouteRegistrar {
        return (new RouteRegistrar($this))->name($value);
    }

    public function domain(string $value): RouteRegistrar {
        return (new RouteRegistrar($this))->domain($value);
    }

    public function metadata(RouteMetadata $metadata): RouteRegistrar {
        return (new RouteRegistrar($this))->metadata($metadata);
    }

    public function scopeBindings(): RouteRegistrar {
        return (new RouteRegistrar($this))->scopeBindings();
    }

    public function withoutScopedBindings(): RouteRegistrar {
        return (new RouteRegistrar($this))->withoutScopedBindings();
    }

    // The container's dispatchers when it binds them, as Laravel's Route
    // resolves them.
    public function controllerDispatcher(): Contracts\ControllerDispatcher {
        $container = $this->container;
        return $container is nonnull &&
            $container->bound<Contracts\ControllerDispatcher>()
            ? $container->get<Contracts\ControllerDispatcher>()
            : new ControllerDispatcher($container);
    }

    public function callableDispatcher(): Contracts\CallableDispatcher {
        $container = $this->container;
        return $container is nonnull &&
            $container->bound<Contracts\CallableDispatcher>()
            ? $container->get<Contracts\CallableDispatcher>()
            : new CallableDispatcher($container);
    }

    public function setContainer(
        \Illuminate\Container\Container $container,
    ): this {
        $this->container = $container;
        return $this;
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

    // A constraint on every route parameter with this name, applied to the
    // routes registered after it, as in Laravel; route constraints take
    // precedence.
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

    // The priority list with the before and after edits applied, as
    // Laravel's list reads once they are made. An anchor matches the same
    // entry or a reference with the same name; sorting applies the edits
    // again over the resolved handlers.
    public function getMiddlewarePriority(): vec<RouteMiddleware> {
        $priority = $this->middlewarePriority;
        foreach ($this->middlewarePriorityEdits as list($edit, $after)) {
            $middleware = $edit['middleware'];
            if (
                C\any(
                    $priority,
                    $e ==> self::samePriorityEntry($e, $middleware),
                )
            )
                continue;
            $candidates = vec[];
            foreach ($edit['anchors'] as $anchor) {
                $index = C\find_key(
                    $priority,
                    $existing ==> self::samePriorityEntry($existing, $anchor),
                );
                if ($index is nonnull)
                    $candidates[] = $after ? $index + 1 : $index;
            }
            $position = $after
                ? \HH\Lib\Math\max($candidates)
                : \HH\Lib\Math\min($candidates);
            $priority = $position is null
                ? Vec\concat($priority, vec[$middleware])
                : Vec\concat(
                    Vec\take($priority, $position),
                    vec[$middleware],
                    Vec\drop($priority, $position),
                );
        }
        return $priority;
    }

    private static function samePriorityEntry(
        RouteMiddleware $a,
        RouteMiddleware $b,
    ): bool {
        if ($a === $b) return true;
        return $a is MiddlewareReference &&
            $b is MiddlewareReference &&
            $a->name() === $b->name() &&
            $a->isGroup() === $b->isGroup();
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
        if ($prefix === '') return $path;
        return $path === '/' ? $prefix : $prefix.'/'.Str\trim_left($path, '/');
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

    private function getRouteByName(string $name): Route {
        $route = $this->routes->getByName($name);
        if ($route is nonnull) return $route;
        throw new \HackCompat\Routing\RouteNotFoundException(
            'Route ['.$name.'] not defined.',
        );
    }

    public function url(
        string $name,
        dict<string, string> $parameters,
    ): string {
        return RouteUrlGenerator::replaceRouteParameters(
            $this->getRouteByName($name),
            $parameters,
        );
    }

    // Laravel's Route::where($where) through Router::__call: a registrar
    // whose routes get the given parameter constraints.
    public function where(ResourceConstraints $where): RouteRegistrar {
        return (new RouteRegistrar($this))->where($where);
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

    // Get the underlying route collection.
    public function getRoutes(): RouteCollection {
        return $this->routes;
    }

    // Set the route collection instance.
    public function setRoutes(RouteCollection $routes): void {
        foreach ($routes->getRoutes() as $route)
            $route->setRouter($this);
        $this->routes = $routes;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Route registration returns its configurable definition. */
    public function fallback(RouteHandlerInput $action): Route {
        $uri = RouteUri::parse($this->path('/{fallbackPlaceholder...}'));
        RoutePath::validate($uri->uri);
        $domain = $this->groupDomain();
        $route = $this->newRoute(
            vec[\Hacklar\Method::GET, \Hacklar\Method::HEAD],
            $uri,
            $this->convertToControllerAction($action),
            $this->group['middleware'] ?? vec[],
            null,
            $domain,
        );
        if ($this->hasGroupStack())
            $this->mergeGroupAttributesIntoRoute($route);
        $this->addWhereClausesToRoute($route);
        $this->routes->add($route->fallback());
        return $route;
    }

    private function groupDomain(): ?RouteDomain {
        $pattern = $this->group['domain'] ?? null;
        return $pattern is null ? null : new RouteDomain($pattern);
    }

    private function registerRoute(
        RouteMethods $method,
        string $path,
        RouteHandlerInput $handler,
        vec<RouteMiddleware> $middleware = vec[],
        ?string $name = null,
    ): Route {
        return $this->routes->add(
            $this->createRoute($method, $path, $handler, $middleware, $name),
        );
    }

    // Create a new route instance: the action is resolved against the
    // group controller, then the group attributes and the router's
    // patterns are merged in. The URI is already prefixed. A route
    // replacing one at the same address keeps its name.
    protected function createRoute(
        RouteMethods $methods,
        string $uri,
        RouteHandlerInput $action,
        vec<RouteMiddleware> $middleware = vec[],
        ?string $name = null,
    ): Route {
        $handler = $this->convertToControllerAction($action);
        $parsed = RouteUri::parse($uri);
        RoutePath::validate($parsed->uri);
        $expanded = $methods is vec<_> ? keyset($methods) : keyset[$methods];
        invariant(!C\is_empty($expanded), 'A route needs at least one verb');
        if (C\contains($expanded, \Hacklar\Method::GET))
            $expanded[] = \Hacklar\Method::HEAD;
        $verbs = vec($expanded);
        $domain = $this->groupDomain();
        $address = ($domain?->pattern() ?? '').$parsed->uri;
        $previous = $this->routes->getRoute((string)$verbs[0], $address);
        $route = $this->newRoute(
            $verbs,
            $parsed,
            $handler,
            Vec\concat($this->group['middleware'] ?? vec[], $middleware),
            $name is null ? $previous?->getName() : null,
            $domain,
        );
        if ($this->hasGroupStack())
            $this->mergeGroupAttributesIntoRoute($route);
        $this->addWhereClausesToRoute($route);
        if ($name is nonnull) $route = $route->name($name);
        return $route;
    }

    // Determine if the action is routing to a controller: a method name
    // of the group controller, or a controller action.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function actionReferencesController(
        RouteHandlerInput $action,
    ): bool {
        return $action is string || $action is \Hacklar\ControllerAction;
    }

    // Resolve a method name against the group controller.
    protected function convertToControllerAction(
        RouteHandlerInput $action,
    ): RouteHandler {
        return $action is string
            ? $this->prependGroupController($action)
            : $action;
    }

    // The group controller's action for a method name. Laravel prefixes
    // "Controller@"; the group controller here holds typed actions.
    protected function prependGroupController(string $method): RouteHandler {
        return RouteAction::parse($method, $this->group['controller'] ?? null);
    }

    // Create a new Route object.
    public function newRoute(
        vec<\Hacklar\Method> $methods,
        RouteUri $uri,
        RouteHandler $action,
        vec<RouteMiddleware> $middleware = vec[],
        ?string $name = null,
        ?RouteDomain $domain = null,
    ): Route {
        $route = (
            new Route(
                $methods,
                $uri,
                $action,
                $middleware,
                $this->group['as'] ?? '',
                $name,
                $domain,
            )
        )
            ->setRouter($this);
        $container = $this->container;
        if ($container is nonnull) $route->setContainer($container);
        return $route;
    }

    // Merge the group stack with the route's attributes.
    protected function mergeGroupAttributesIntoRoute(Route $route): void {
        $route->withGroupPrefix($this->group['prefix'] ?? '')
            ->setMetadata($this->group['metadata'] ?? dict[]);
        $excluded = $this->group['excluded_middleware'] ?? vec[];
        if (!C\is_empty($excluded)) $route->withoutMiddleware($excluded);
        $scopeBindings = $this->group['scope_bindings'] ?? null;
        if ($scopeBindings === true) $route->scopeBindings();
        else if ($scopeBindings === false) $route->withoutScopedBindings();
        $missing = $this->group['missing'] ?? null;
        if ($missing is nonnull && $route->getMissing() is null)
            $route->missing($missing);
    }

    // Add the necessary where clauses to the route based on its initial
    // registration: the router's patterns, then the group's constraints.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the route. */
    protected function addWhereClausesToRoute(Route $route): Route {
        return $route->where(
            Dict\merge($this->patterns, $this->group['where'] ?? dict[]),
        );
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

    // Register a new QUERY route with the router.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function query(string $uri, RouteHandlerInput $action): Route {
        return $this->addRoute(\Hacklar\Method::QUERY, $uri, $action);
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
                \Hacklar\Method::QUERY,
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

    // Register a new route that returns a view, through ViewController as
    // in Laravel; the view, data, status and headers are passed to it
    // rather than set as route defaults. The response factory comes from
    // the router's container.
    public function view(
        string $uri,
        string $view,
        \Illuminate\Contracts\View\ViewData $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Route {
        return $this->match(
            vec[\Hacklar\Method::GET, \Hacklar\Method::HEAD],
            $uri,
            async $request ==> {
                $container = $this->container;
                invariant(
                    $container is nonnull,
                    'Router::view() needs the router\'s container',
                );
                return await (
                    new ViewController(
                        $container->get<
                            \Illuminate\Contracts\Routing\ResponseFactory,
                        >(),
                    )
                )->invoke($request, $view, $data, $status, $headers);
            },
        );
    }

    public function has(string ...$names): bool {
        return !C\is_empty($names) &&
            C\every(
                $names,
                $name ==> $this->routes->getByName($name) is nonnull,
            );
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

    // Alias for the currentRouteUses method, with patterns.
    public function uses(string ...$patterns): bool {
        $action = $this->currentRouteAction();
        return $action is nonnull &&
            C\any(
                $patterns,
                $pattern ==> \Illuminate\Support\Str::is($pattern, $action),
            );
    }

    // Get a route parameter for the current route.
    public function input(string $key, mixed $default = null): mixed {
        return $this->current?->parameter($key, $default) ?? $default;
    }

    // Set the unmapped global resource parameters to singular.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function singularResourceParameters(bool $singular = true): void {
        ResourceRegistrar::singularParameters($singular);
    }

    // Register an array of resource controllers that can be soft deleted.
    public function softDeletableResources(
        dict<string, ResourceRegistrationActions> $resources,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ResourceOptions $options = shape(),
    ): void {
        foreach ($resources as $name => $actions) {
            foreach ($this->resource($name, null, $actions, $options) as $route)
                $route->withTrashed();
        }
    }

    // Register a callback to run after implicit bindings are substituted.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function substituteImplicitBindingsUsing(
        ImplicitBindingCallback $callback,
    ): this {
        $this->implicitBindingCallback = $callback;
        return $this;
    }

    // Dispatch the request to a route and return the response.
    public async function dispatchToRoute(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        return await $this->runRoute(
            $request,
            await $this->findRoute($request),
            null,
        );
    }

    // Return the response returned by the named route, run against the
    // current request.
    public async function respondWithRoute(
        string $name,
    ): Awaitable<\Illuminate\Http\Response> {
        $request = $this->currentRequest;
        invariant($request is nonnull, 'There is no current request.');
        $route = $this->getRouteByName($name)->bind($request);
        return await $this->runRoute($request, $route, null);
    }

    // Laravel's static toResponse: a Responsable becomes its response,
    // a response is kept, a string becomes an HTML response and any other
    // value a JSON response. A 304 drops its body.
    public static function toResponse(
        \Illuminate\Http\Request $request,
        mixed $response,
    ): \Illuminate\Http\Response {
        if ($response is \Illuminate\Contracts\Support\Responsable)
            $response = $response->toResponse($request);
        if (!($response is \Illuminate\Http\Response)) {
            $response = $response is string || $response is null
                ? new \Illuminate\Http\Response(
                    $response ?? '',
                    200,
                    dict['Content-Type' => 'text/html'],
                )
                : \Illuminate\Http\Response::json($response);
        }
        if ($response->getStatusCode() === 304) $response->setContent('');
        return $response;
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
            // Each request gets its own copy of the form request, which
            // binds the request it validates.
            async $r ==> await $handler($r, await (clone $form)->validated($r)),
        )
            ->withPrecognitiveAction(async $r ==> {
                await (clone $form)->validateResolved($r);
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
                $id = \filter_var(
                    $route->parameter('id') as string,
                    \FILTER_VALIDATE_INT,
                );
                if (!($id is int))
                    throw new \Hacklar\HttpError(404, 'Not found');
                $model = await $find($id);
                if ($model is null)
                    throw new \Hacklar\HttpError(404, 'Not found');
                $route->setParameter('id', $model);
                return await $handler($r, $model);
            },
        );
    }

    private static function methodError(
        string $allow,
    ): \Illuminate\Http\Response {
        $r = \Illuminate\Http\Response::json(
            shape('message' => 'Method not allowed'),
            405,
        );
        $r->headers['Allow'] = $allow;
        return $r;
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

    // Substitute the implicit route bindings for the given route.
    public async function substituteImplicitBindings(
        Route $route,
    ): Awaitable<void> {
        $default = async () ==> {
            if (!C\is_empty($route->modelBindings()))
                await ImplicitRouteBinding::resolveForRoute($route);
        };
        $callback = $this->implicitBindingCallback;
        if ($callback is null) {
            await $default();
        } else {
            await $callback($this->container, $route, $default);
        }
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

    // Dispatch the request to the application. The 405 Laravel's route
    // collection throws is rendered here, with the Allow header, since the
    // router has no exception handler.
    public async function dispatch(
        \Illuminate\Http\Request $request,
        ?ValidationRedirectRenderer $renderValidationRedirect = null,
        ?PipelineExceptionRenderer $renderException = null,
    ): Awaitable<\Illuminate\Http\Response> {
        $this->currentRequest = $request;
        $request->setRouteResolver(() ==> null);
        $request->middlewareStack->selectRoute(vec[]);
        try {
            $route = await $this->findRoute($request);
        } catch (\Hacklar\HttpError $error) {
            if ($error->status !== 405) throw $error;
            return self::methodError($error->headers['Allow'] ?? '');
        }
        return await $this->runRoute(
            $request,
            $route,
            $renderValidationRedirect,
            $renderException,
        );
    }

    // Find the route matching a given request.
    protected async function findRoute(
        \Illuminate\Http\Request $request,
    ): Awaitable<Route> {
        // The previous request's route is cleared before matching, so a
        // request that matches nothing leaves no current route.
        $this->current = null;
        await $this->events?->dispatch(new Events\Routing($request));
        $route = $this->routes->match($request);
        $route->setRouter($this);
        $this->current = $route;
        return $route;
    }

    // Return the response for the given route.
    protected async function runRoute(
        \Illuminate\Http\Request $request,
        Route $route,
        ?ValidationRedirectRenderer $renderValidationRedirect,
        ?PipelineExceptionRenderer $renderException = null,
    ): Awaitable<\Illuminate\Http\Response> {
        $request->setRouteResolver(() ==> $route);
        await $this->routeMatched($route, $request);
        return await $this->prepareResponse(
            $request,
            await $this->runRouteWithinStack(
                $route,
                $request,
                $renderValidationRedirect,
                $renderException,
            ),
        );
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

    // Laravel converts the route's return value to a response here and
    // prepares it; route actions already return responses, so only the
    // preparing and the events remain.
    public async function prepareResponse(
        \Illuminate\Http\Request $request,
        \Illuminate\Http\Response $response,
    ): Awaitable<\Illuminate\Http\Response> {
        self::prepareContentType($response);
        // Symfony's Response::prepare() sends no body for a HEAD request.
        if ($request->method === 'HEAD') $response->withoutBody();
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

    // Symfony's Response::prepare() as far as the Content-Type goes:
    // responses with content default to text/html, and text types gain
    // the utf-8 charset.
    private static function prepareContentType(
        \Illuminate\Http\Response $response,
    ): void {
        $status = $response->getStatusCode();
        if ($status < 200 || $status === 204 || $status === 304) return;
        $type = null;
        foreach ($response->headers as $name => $value) {
            if (Str\lowercase($name) === 'content-type') $type = $value;
        }
        if ($type is null) {
            $response->header('Content-Type', 'text/html; charset=utf-8');
        } else if (
            Str\starts_with_ci($type, 'text/') &&
            !Str\contains_ci($type, 'charset')
        ) {
            $response->header('Content-Type', $type.'; charset=utf-8');
        }
    }

    protected function runRouteWithinStack(
        Route $route,
        \Illuminate\Http\Request $request,
        ?ValidationRedirectRenderer $renderValidationRedirect,
        ?PipelineExceptionRenderer $renderException = null,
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
        $request->middlewareStack->selectRoute(
            $request->middlewareStack->isDisabled()
                ? vec[]
                : $this->gatherRouteMiddleware($route),
        );
        $middleware = $request->middlewareStack->routeMiddleware();
        return (new Pipeline($this->container, $renderException))
            ->send($request)
            ->through(HttpMiddlewareStack::handlers($middleware))
            ->then($destination);
    }
}
