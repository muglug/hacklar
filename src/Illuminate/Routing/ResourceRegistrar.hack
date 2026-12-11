namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type HH\Lib\Ref;
use type Hacklar\{Method, ResourceController, RouteModelBinding};

type ResourceActions = shape(
    ?'index' => \HackCompat\Handler,
    ?'create' => \HackCompat\Handler,
    ?'store' => \HackCompat\Handler,
    ?'show' => \HackCompat\Handler,
    ?'edit' => \HackCompat\Handler,
    ?'update' => \HackCompat\Handler,
    ?'destroy' => \HackCompat\Handler,
);

case type ResourceRegistrationActions = ResourceActions | ResourceController;
case type ResourceNames = string | dict<string, string>;
// The creatable and destroyable flags apply to singleton registrations.
type ResourceOptions = shape(
    ?'only' => vec<string>,
    ?'except' => vec<string>,
    ?'names' => ResourceNames,
    ?'as' => string,
    ?'parameters' => dict<string, string>,
    ?'middleware' => vec<RouteMiddleware>,
    ?'middleware_for' => dict<string, vec<RouteMiddleware>>,
    ?'excluded_middleware' => vec<RouteMiddleware>,
    ?'excluded_middleware_for' => dict<string, vec<RouteMiddleware>>,
    ?'wheres' => ResourceConstraints,
    ?'model_bindings' => dict<string, RouteModelBinding>,
    ?'binding_fields' => dict<string, ?string>,
    ?'missing' => MissingRouteModelHandler,
    ?'shallow' => bool,
    ?'creatable' => bool,
    ?'destroyable' => bool,
    ?'metadata' => RouteMetadata,
    ?'trashed' => vec<string>,
);

// Laravel's getResourceAction() array: the route name, the handler and the
// middleware to attach.
type ResourceAction = shape(
    'as' => string,
    'uses' => RouteHandler,
    'middleware' => vec<RouteMiddleware>,
);

/**
 * Laravel's Illuminate\Routing\ResourceRegistrar. Actions are typed
 * handlers rather than a controller class name, and a resource may take an
 * explicit path. Wildcards default to 'id' rather than Laravel's singular
 * resource name; singularParameters() switches inferred wildcards to the
 * singular name. Without it, nested parents must name their parameter.
 * register() and singleton() return the routes rather than a
 * RouteCollection.
 */
final class ResourceRegistrar {
    private static dict<string, string> $verbs =
        dict['create' => 'create', 'edit' => 'edit'];
    private static dict<string, string> $parameterMap = dict[];
    private static bool $singularParameters = false;

    // The default actions for a resourceful controller.
    private vec<string> $resourceDefaults =
        vec['index', 'create', 'store', 'show', 'edit', 'update', 'destroy'];
    // The default actions for a singleton resource controller.
    private vec<string> $singletonResourceDefaults =
        vec['show', 'edit', 'update'];
    // The parameters set for this resource instance.
    private dict<string, string> $parameters = dict[];
    // The collection URI, the URI prefix and whether the URI was inferred,
    // for the resource being registered.
    private (string, string, bool) $location = tuple('', '', false);

    public function __construct(private Router $router) {}

    // Merges URI words for the create and edit actions, returning them all.
    public static function verbs(
        dict<string, string> $verbs = dict[],
    ): dict<string, string> {
        foreach ($verbs as $action => $verb) {
            invariant(
                $action === 'create' || $action === 'edit',
                'Unknown resource verb %s',
                $action,
            );
            self::validateInferredSegment($verb);
            self::$verbs[$action] = $verb;
        }
        return self::$verbs;
    }

    // Wildcard names used for resources without a parameters option.
    public static function setParameters(
        dict<string, string> $parameters = dict[],
    ): void {
        self::$parameterMap = $parameters;
    }

    public static function getParameters(): dict<string, string> {
        return self::$parameterMap;
    }

    // Set or unset the unmapped global parameters to singular.
    public static function singularParameters(bool $singular = true): void {
        self::$singularParameters = $singular;
    }

    // Route a resource to its actions.
    public function register(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        $this->parameters = $options['parameters'] ?? dict[];
        $shallow = $options['shallow'] ?? false;
        invariant(
            !$shallow || $path is null,
            'Shallow resource routes require an inferred path',
        );
        if ($path is null && Str\contains($name, '/'))
            return $this->prefixedResource($name, $actions, $options);
        $this->location = $this->resourceLocation($name, $path);
        $actions = self::actionMap($actions);
        $base = $this->getResourceWildcard(C\lastx(Str\split($name, '.')));
        $methods = $this->getResourceMethods($this->resourceDefaults, $options);
        self::assertActions($name, $methods, $actions);
        if (
            $this->location[2] &&
            C\any(
                $methods,
                $m ==>
                    C\contains(keyset['show', 'edit', 'update', 'destroy'], $m),
            )
        )
            self::assertUniqueParameters(
                $this->memberUri($name, $this->getShallowName($name, $options)).
                '/{'.
                $base.
                '}',
            );
        $routes = vec[];
        foreach ($methods as $m) {
            $action = $actions[$m];
            $forMethod = self::optionsForMethod($options, $m);
            $route = $this->bindResourceRoute(
                $m,
                $forMethod,
                $this->addResourceRoute($m, $name, $base, $action, $forMethod),
            );
            $trashed = $options['trashed'] ?? null;
            if (
                $trashed is nonnull &&
                C\contains(
                    C\is_empty($trashed)
                        ? Vec\filter(
                            $methods,
                            $method ==> C\contains(
                                keyset['show', 'edit', 'update'],
                                $method,
                            ),
                        )
                        : $trashed,
                    $m,
                )
            )
                $route->withTrashed();
            $routes[] = $route;
        }
        return $routes;
    }

    // Route a singleton resource to its actions.
    public function singleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        $this->parameters = $options['parameters'] ?? dict[];
        invariant(
            !($options['shallow'] ?? false),
            'Shallow routing applies to collection resources',
        );
        if ($path is null && Str\contains($name, '/'))
            return $this->prefixedSingleton($name, $actions, $options);
        $this->location = $this->resourceLocation($name, $path);
        $actions = self::actionMap($actions);
        $defaults = $this->singletonResourceDefaults;
        if ($options['creatable'] ?? false) {
            $defaults =
                Vec\concat($defaults, vec['create', 'store', 'destroy']);
        } else if ($options['destroyable'] ?? false) {
            $defaults[] = 'destroy';
        }
        $methods = $this->getResourceMethods($defaults, $options);
        self::assertActions($name, $methods, $actions);
        $routes = vec[];
        foreach ($methods as $m) {
            $action = $actions[$m];
            $forMethod = self::optionsForMethod($options, $m);
            $routes[] = $this->bindResourceRoute(
                $m,
                $forMethod,
                $this->addSingletonRoute($m, $name, $action, $forMethod),
            );
        }
        return $routes;
    }

    // Every selected action needs a handler; checked before any route is
    // registered.
    private static function assertActions(
        string $name,
        vec<string> $methods,
        dict<string, RouteHandler> $actions,
    ): void {
        foreach ($methods as $m) {
            invariant(
                C\contains_key($actions, $m),
                'Missing resource action %s.%s',
                $name,
                $m,
            );
        }
    }

    // An inferred URI may not repeat a parameter.
    private static function assertUniqueParameters(string $uri): void {
        $parameters = Vec\filter(
            Str\split($uri, '/'),
            $part ==> Str\starts_with($part, '{'),
        );
        invariant(
            C\count($parameters) === C\count(keyset($parameters)),
            'Duplicate parameter in inferred resource route %s',
            $uri,
        );
    }

    // The actions by method name: Hack shapes take literal keys.
    private static function actionMap(
        ResourceRegistrationActions $actions,
    ): dict<string, RouteHandler> {
        if ($actions is ResourceController) return $actions->actions();
        $map = dict[];
        foreach (
            dict[
                'index' => $actions['index'] ?? null,
                'create' => $actions['create'] ?? null,
                'store' => $actions['store'] ?? null,
                'show' => $actions['show'] ?? null,
                'edit' => $actions['edit'] ?? null,
                'update' => $actions['update'] ?? null,
                'destroy' => $actions['destroy'] ?? null,
            ] as $m => $action
        ) {
            if ($action is nonnull) $map[$m] = $action;
        }
        return $map;
    }

    // As Laravel's $this->{'addResource'.ucfirst($m)}(...).
    private function addResourceRoute(
        string $m,
        string $name,
        string $base,
        RouteHandler $action,
        ResourceOptions $options,
    ): Route {
        switch ($m) {
            case 'index':
                return $this->addResourceIndex($name, $base, $action, $options);
            case 'create':
                return
                    $this->addResourceCreate($name, $base, $action, $options);
            case 'store':
                return $this->addResourceStore($name, $base, $action, $options);
            case 'show':
                return $this->addResourceShow($name, $base, $action, $options);
            case 'edit':
                return $this->addResourceEdit($name, $base, $action, $options);
            case 'update':
                return
                    $this->addResourceUpdate($name, $base, $action, $options);
            default:
                return
                    $this->addResourceDestroy($name, $base, $action, $options);
        }
    }

    // As Laravel's $this->{'addSingleton'.ucfirst($m)}(...).
    private function addSingletonRoute(
        string $m,
        string $name,
        RouteHandler $action,
        ResourceOptions $options,
    ): Route {
        switch ($m) {
            case 'create':
                return $this->addSingletonCreate($name, $action, $options);
            case 'store':
                return $this->addSingletonStore($name, $action, $options);
            case 'show':
                return $this->addSingletonShow($name, $action, $options);
            case 'edit':
                return $this->addSingletonEdit($name, $action, $options);
            case 'update':
                return $this->addSingletonUpdate($name, $action, $options);
            default:
                return $this->addSingletonDestroy($name, $action, $options);
        }
    }

    // Laravel copies middleware_for and excluded_middleware_for into the
    // options for one action.
    private static function optionsForMethod(
        ResourceOptions $options,
        string $m,
    ): ResourceOptions {
        $middleware = $options['middleware_for'][$m] ?? null;
        if ($middleware is nonnull) $options['middleware'] = $middleware;
        $excluded = $options['excluded_middleware_for'][$m] ?? null;
        if ($excluded is nonnull)
            $options['excluded_middleware'] = Router::uniqueMiddleware(
                Vec\concat($options['excluded_middleware'] ?? vec[], $excluded),
            );
        return $options;
    }

    // Build a set of prefixed resource routes.
    protected function prefixedResource(
        string $name,
        ResourceRegistrationActions $actions,
        ResourceOptions $options,
    ): vec<Route> {
        list($name, $prefix) = $this->getResourcePrefix($name);
        $routes = new Ref<vec<Route>>(vec[]);
        $this->router->group(
            shape('prefix' => $prefix),
            $me ==> {
                $routes->value = $me->resource($name, null, $actions, $options);
            },
        );
        return $routes->value;
    }

    // Build a set of prefixed singleton routes.
    protected function prefixedSingleton(
        string $name,
        ResourceRegistrationActions $actions,
        ResourceOptions $options,
    ): vec<Route> {
        list($name, $prefix) = $this->getResourcePrefix($name);
        $routes = new Ref<vec<Route>>(vec[]);
        $this->router->group(
            shape('prefix' => $prefix),
            $me ==> {
                $routes->value =
                    $me->singleton($name, null, $actions, $options);
            },
        );
        return $routes->value;
    }

    // The collection URI and prefix of a resource, with whether they were
    // inferred from its name.
    private function resourceLocation(
        string $name,
        ?string $path,
    ): (string, string, bool) {
        if ($path is nonnull)
            return tuple(self::basePath($name, $path), '', false);
        return tuple('/'.$this->getResourceUri($name), '', true);
    }

    // Extract the resource and prefix from a resource name.
    protected function getResourcePrefix(string $name): (string, string) {
        $segments = Str\split(Str\trim_left($name, '/'), '/');
        $prefix = Vec\take($segments, C\count($segments) - 1);
        foreach ($prefix as $segment)
            self::validateInferredSegment($segment);
        return tuple(C\lastx($segments), Str\join($prefix, '/'));
    }

    // Get the applicable resource methods.
    protected function getResourceMethods(
        vec<string> $defaults,
        ResourceOptions $options,
    ): vec<string> {
        $only = $options['only'] ?? null;
        $except = $options['except'] ?? vec[];
        return Vec\filter(
            $defaults,
            $m ==> ($only is null || C\contains($only, $m)) &&
                !C\contains($except, $m),
        );
    }

    // The collection URI of the resource being registered.
    private function collectionUri(): string {
        $uri = $this->location[0];
        return $uri === '' ? '/' : $uri;
    }

    // The member URI (without its wildcard) of the resource being
    // registered, with shallowness applied.
    private function memberUri(string $name, string $shallow): string {
        if ($shallow === $name) return $this->location[0];
        return '/'.$this->getResourceUri($shallow);
    }

    // Add the index method for a resourceful route.
    protected function addResourceIndex(
        string $name,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $base,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        Shapes::removeKey(inout $options, 'missing');
        $action =
            $this->getResourceAction($name, $controller, 'index', $options);
        return $this->addResource(
            vec[Method::GET],
            $this->collectionUri(),
            $action,
            $options,
        );
    }

    // Add the create method for a resourceful route.
    protected function addResourceCreate(
        string $name,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $base,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        Shapes::removeKey(inout $options, 'missing');
        $action =
            $this->getResourceAction($name, $controller, 'create', $options);
        return $this->addResource(
            vec[Method::GET],
            $this->location[0].'/'.(self::$verbs['create'] ?? 'create'),
            $action,
            $options,
        );
    }

    // Add the store method for a resourceful route.
    protected function addResourceStore(
        string $name,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $base,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        Shapes::removeKey(inout $options, 'missing');
        $action =
            $this->getResourceAction($name, $controller, 'store', $options);
        return $this->addResource(
            vec[Method::POST],
            $this->collectionUri(),
            $action,
            $options,
        );
    }

    // Add the show method for a resourceful route.
    protected function addResourceShow(
        string $name,
        string $base,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        $shallow = $this->getShallowName($name, $options);
        $action =
            $this->getResourceAction($shallow, $controller, 'show', $options);
        return $this->addResource(
            vec[Method::GET],
            $this->memberUri($name, $shallow).'/{'.$base.'}',
            $action,
            $options,
        );
    }

    // Add the edit method for a resourceful route.
    protected function addResourceEdit(
        string $name,
        string $base,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        $shallow = $this->getShallowName($name, $options);
        $action =
            $this->getResourceAction($shallow, $controller, 'edit', $options);
        return $this->addResource(
            vec[Method::GET],
            $this->memberUri($name, $shallow).
            '/{'.
            $base.
            '}/'.
            (self::$verbs['edit'] ?? 'edit'),
            $action,
            $options,
        );
    }

    // Add the update method for a resourceful route.
    protected function addResourceUpdate(
        string $name,
        string $base,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        $shallow = $this->getShallowName($name, $options);
        $action =
            $this->getResourceAction($shallow, $controller, 'update', $options);
        return $this->addResource(
            vec[Method::PUT, Method::PATCH],
            $this->memberUri($name, $shallow).'/{'.$base.'}',
            $action,
            $options,
        );
    }

    // Add the destroy method for a resourceful route.
    protected function addResourceDestroy(
        string $name,
        string $base,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        $shallow = $this->getShallowName($name, $options);
        $action = $this->getResourceAction(
            $shallow,
            $controller,
            'destroy',
            $options,
        );
        return $this->addResource(
            vec[Method::DELETE],
            $this->memberUri($name, $shallow).'/{'.$base.'}',
            $action,
            $options,
        );
    }

    // Add the create method for a singleton route.
    protected function addSingletonCreate(
        string $name,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        Shapes::removeKey(inout $options, 'missing');
        $action =
            $this->getResourceAction($name, $controller, 'create', $options);
        return $this->addResource(
            vec[Method::GET],
            $this->location[0].'/'.(self::$verbs['create'] ?? 'create'),
            $action,
            $options,
        );
    }

    // Add the store method for a singleton route.
    protected function addSingletonStore(
        string $name,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        Shapes::removeKey(inout $options, 'missing');
        $action =
            $this->getResourceAction($name, $controller, 'store', $options);
        return $this->addResource(
            vec[Method::POST],
            $this->collectionUri(),
            $action,
            $options,
        );
    }

    // Add the show method for a singleton route.
    protected function addSingletonShow(
        string $name,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        Shapes::removeKey(inout $options, 'missing');
        $action =
            $this->getResourceAction($name, $controller, 'show', $options);
        return $this->addResource(
            vec[Method::GET],
            $this->collectionUri(),
            $action,
            $options,
        );
    }

    // Add the edit method for a singleton route.
    protected function addSingletonEdit(
        string $name,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        $action =
            $this->getResourceAction($name, $controller, 'edit', $options);
        return $this->addResource(
            vec[Method::GET],
            $this->location[0].'/'.(self::$verbs['edit'] ?? 'edit'),
            $action,
            $options,
        );
    }

    // Add the update method for a singleton route.
    protected function addSingletonUpdate(
        string $name,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        $action =
            $this->getResourceAction($name, $controller, 'update', $options);
        return $this->addResource(
            vec[Method::PUT, Method::PATCH],
            $this->collectionUri(),
            $action,
            $options,
        );
    }

    // Add the destroy method for a singleton route.
    protected function addSingletonDestroy(
        string $name,
        RouteHandler $controller,
        ResourceOptions $options,
    ): Route {
        $action =
            $this->getResourceAction($name, $controller, 'destroy', $options);
        return $this->addResource(
            vec[Method::DELETE],
            $this->collectionUri(),
            $action,
            $options,
        );
    }

    // Registers one resource route with its action's name, middleware,
    // constraints and missing-model handler.
    private function addResource(
        vec<Method> $verbs,
        string $uri,
        ResourceAction $action,
        ResourceOptions $options,
    ): Route {
        $route = $this->router
            ->named(
                $verbs,
                $action['as'],
                $uri,
                $action['uses'],
                $action['middleware'],
            )
            ->where($options['wheres'] ?? dict[]);
        $excluded = $options['excluded_middleware'] ?? vec[];
        if (!C\is_empty($excluded))
            $route =
                $route->withoutMiddleware(Router::uniqueMiddleware($excluded));
        $missing = $options['missing'] ?? null;
        if ($missing is nonnull) $route = $route->missing($missing);
        $metadata = $options['metadata'] ?? null;
        if ($metadata is nonnull) $route = $route->metadata($metadata);
        return $route;
    }

    // Applies the model_bindings and binding_fields options to a route.
    private function bindResourceRoute(
        string $_method,
        ResourceOptions $options,
        Route $route,
    ): Route {
        $bindings = $options['model_bindings'] ?? dict[];
        $fields = $options['binding_fields'] ?? null;
        if ($fields is nonnull)
            $this->setResourceBindingFields($route, $fields);
        if (!C\is_empty($bindings)) {
            $route = $route->bindModels(Dict\filter_keys(
                $bindings,
                $parameter ==> C\contains($route->parameterNames(), $parameter),
            ));
        }
        return $route;
    }

    // Set the route's binding fields if the resource is scoped.
    protected function setResourceBindingFields(
        Route $route,
        dict<string, ?string> $bindingFields,
    ): void {
        $fields = $route->bindingFields();
        foreach ($route->parameterNames() as $parameter) {
            $fields[$parameter] = C\contains_key($bindingFields, $parameter)
                ? $bindingFields[$parameter]
                : ($fields[$parameter] ?? null);
        }
        $route->setBindingFields($fields);
    }

    // Get the base resource URI for a given resource, without the
    // resource's own wildcard.
    public function getResourceUri(string $resource): string {
        $segments = Str\split($resource, '.');
        foreach ($segments as $segment)
            self::validateInferredSegment($segment);
        if (C\count($segments) === 1) return $resource;
        $uri = $this->getNestedResourceUri($segments);
        return Str\strip_suffix(
            $uri,
            '/{'.$this->getResourceWildcard(C\lastx($segments)).'}',
        );
    }

    // Get the URI for a nested resource segment array.
    protected function getNestedResourceUri(vec<string> $segments): string {
        $seen = keyset[];
        $parts = vec[];
        $leaf = C\count($segments) - 1;
        foreach ($segments as $index => $segment) {
            if (
                $index !== $leaf &&
                !self::$singularParameters &&
                !C\contains_key($this->parameters, $segment) &&
                !C\contains_key(self::$parameterMap, $segment)
            ) {
                invariant_violation(
                    'Missing resource parent parameter for %s',
                    $segment,
                );
            }
            $parameter = $this->getResourceWildcard($segment);
            invariant(
                $index === $leaf || !C\contains($seen, $parameter),
                'Duplicate resource parent parameter %s',
                $parameter,
            );
            $seen[] = $parameter;
            $parts[] = $segment.'/{'.$parameter.'}';
        }
        return Str\join($parts, '/');
    }

    private static function validateInferredSegment(string $segment): void {
        invariant(
            $segment !== '' &&
                $segment !== '.' &&
                $segment !== '..' &&
                !Regex\matches($segment, re'/[\x00-\x20\x7f{}?#]/'),
            'Invalid resource segment %s',
            $segment,
        );
    }

    private static function basePath(string $name, string $path): string {
        invariant($name !== '', 'A resource needs a name');
        invariant(
            Str\starts_with($path, '/'),
            'A resource path must start with /',
        );
        return Str\trim_right($path, '/');
    }

    // Format a resource parameter for usage.
    public function getResourceWildcard(string $value): string {
        $value = C\lastx(Str\split($value, '.'));
        $mapped =
            $this->parameters[$value] ?? self::$parameterMap[$value] ?? null;
        $parameter = Str\replace(
            $mapped ??
                (
                    self::$singularParameters
                        ? \Illuminate\Support\Str::singular($value)
                        : 'id'
                ),
            '-',
            '_',
        );
        invariant(
            Regex\matches($parameter, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
            'Invalid resource parameter %s',
            $parameter,
        );
        return $parameter;
    }

    // Get the action for a resource route: its name, handler and
    // middleware.
    protected function getResourceAction(
        string $resource,
        RouteHandler $controller,
        string $method,
        ResourceOptions $options,
    ): ResourceAction {
        return shape(
            'as' => $this->getResourceRouteName($resource, $method, $options),
            'uses' => $controller,
            'middleware' => $options['middleware'] ?? vec[],
        );
    }

    // Get the name for a given resource with shallowness applied when
    // applicable.
    protected function getShallowName(
        string $name,
        ResourceOptions $options,
    ): string {
        return ($options['shallow'] ?? false)
            ? C\lastx(Str\split($name, '.'))
            : $name;
    }

    // Get the name for a given resource.
    protected function getResourceRouteName(
        string $resource,
        string $method,
        ResourceOptions $options,
    ): string {
        $names = $options['names'] ?? null;
        $specific = $names is dict<_, _> ? $names[$method] ?? null : null;
        if ($specific is nonnull) return $specific;

        $name = $names is string ? $names : $resource;
        $prefix = $options['as'] ?? '';
        return Str\trim($prefix.'.'.$name.'.'.$method, '.');
    }
}
