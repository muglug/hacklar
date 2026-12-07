namespace Illuminate\Routing;

use namespace HH\Lib\{C, Regex, Str, Vec};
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
);

final class ResourceRegistrar {
    private static dict<string, string> $verbs =
        dict['create' => 'create', 'edit' => 'edit'];
    private static dict<string, string> $parameterMap = dict[];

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

    public function register(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        $actions =
            $actions is ResourceController ? $actions->actions() : $actions;
        $shallow = $options['shallow'] ?? false;
        invariant(
            !$shallow || $path is null,
            'Shallow resource routes require an inferred path',
        );
        $parameters = $options['parameters'] ?? dict[];
        list($name, $base, $prefix) =
            $this->resourceLocation($name, $path, $parameters);
        $collection = $base === '' ? '/' : $base;
        $parameter = $this->getResourceWildcard($name, $parameters);
        $memberName = $this->getShallowName($name, $options);
        $memberBase = $memberName === $name ? $base : $prefix.'/'.$memberName;
        $item = $memberBase.'/{'.$parameter.'}';

        $definitions = vec[
            tuple(
                'index',
                vec[Method::GET],
                $collection,
                $actions['index'] ?? null,
            ),
            tuple(
                'create',
                vec[Method::GET],
                $base.'/'.(self::$verbs['create'] ?? 'create'),
                $actions['create'] ?? null,
            ),
            tuple(
                'store',
                vec[Method::POST],
                $collection,
                $actions['store'] ?? null,
            ),
            tuple('show', vec[Method::GET], $item, $actions['show'] ?? null),
            tuple(
                'edit',
                vec[Method::GET],
                $item.'/'.(self::$verbs['edit'] ?? 'edit'),
                $actions['edit'] ?? null,
            ),
            tuple(
                'update',
                vec[Method::PUT, Method::PATCH],
                $item,
                $actions['update'] ?? null,
            ),
            tuple(
                'destroy',
                vec[Method::DELETE],
                $item,
                $actions['destroy'] ?? null,
            ),
        ];
        return $this->registerDefinitions(
            $name,
            $definitions,
            $options,
            $path is null,
            $memberName,
        );
    }

    public function singleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        $actions =
            $actions is ResourceController ? $actions->actions() : $actions;
        invariant(
            !($options['shallow'] ?? false),
            'Shallow routing applies to collection resources',
        );
        list($name, $base, $_prefix) = $this->resourceLocation(
            $name,
            $path,
            $options['parameters'] ?? dict[],
        );
        $collection = $base === '' ? '/' : $base;
        $definitions = vec[
            tuple(
                'show',
                vec[Method::GET],
                $collection,
                $actions['show'] ?? null,
            ),
            tuple(
                'edit',
                vec[Method::GET],
                $base.'/'.(self::$verbs['edit'] ?? 'edit'),
                $actions['edit'] ?? null,
            ),
            tuple(
                'update',
                vec[Method::PUT, Method::PATCH],
                $collection,
                $actions['update'] ?? null,
            ),
        ];
        $creatable = $options['creatable'] ?? false;
        if ($creatable) {
            $definitions[] = tuple(
                'create',
                vec[Method::GET],
                $base.'/'.(self::$verbs['create'] ?? 'create'),
                $actions['create'] ?? null,
            );
            $definitions[] = tuple(
                'store',
                vec[Method::POST],
                $collection,
                $actions['store'] ?? null,
            );
        }
        if ($creatable || ($options['destroyable'] ?? false)) {
            $definitions[] = tuple(
                'destroy',
                vec[Method::DELETE],
                $collection,
                $actions['destroy'] ?? null,
            );
        }

        return $this->registerDefinitions($name, $definitions, $options);
    }

    private function resourceLocation(
        string $name,
        ?string $path,
        dict<string, string> $parameters,
    ): (string, string, string) {
        if ($path is nonnull)
            return tuple($name, self::basePath($name, $path), '');

        list($resource, $prefix) = $this->getResourcePrefix($name);
        $prefix = $prefix === '' ? '' : '/'.$prefix;
        $uri = $this->getResourceUri($resource, $parameters);
        return tuple($resource, $prefix.'/'.$uri, $prefix);
    }

    protected function getResourcePrefix(string $name): (string, string) {
        $segments = Str\split(Str\trim_left($name, '/'), '/');
        $prefix = Vec\take($segments, C\count($segments) - 1);
        foreach ($prefix as $segment)
            self::validateInferredSegment($segment);
        return tuple(C\lastx($segments), Str\join($prefix, '/'));
    }

    public function getResourceUri(
        string $resource,
        dict<string, string> $parameters = dict[],
    ): string {
        $segments = Str\split($resource, '.');
        $parts = vec[];
        $seen = keyset[];
        $leaf = C\count($segments) - 1;
        foreach ($segments as $index => $segment) {
            self::validateInferredSegment($segment);
            $parts[] = $segment;
            if ($index === $leaf) break;

            invariant(
                C\contains_key($parameters, $segment),
                'Missing resource parent parameter for %s',
                $segment,
            );
            $parameter = $this->getResourceWildcard($segment, $parameters);
            invariant(
                !C\contains($seen, $parameter),
                'Duplicate resource parent parameter %s',
                $parameter,
            );
            $seen[] = $parameter;
            $parts[] = '{'.$parameter.'}';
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

    private function registerDefinitions(
        string $name,
        vec<(string, vec<Method>, string, ?RouteHandler)> $definitions,
        ResourceOptions $options,
        bool $inferred = false,
        ?string $memberName = null,
    ): vec<Route> {
        $only = $options['only'] ?? null;
        $except = $options['except'] ?? vec[];
        $selected = vec[];
        foreach ($definitions as list($method, $verbs, $uri, $action)) {
            if (
                ($only is nonnull && !C\contains($only, $method)) ||
                C\contains($except, $method)
            ) continue;
            invariant(
                $action is nonnull,
                'Missing resource action %s.%s',
                $name,
                $method,
            );
            if ($inferred) {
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
            $resource = $memberName is nonnull &&
                C\contains(keyset['show', 'edit', 'update', 'destroy'], $method)
                ? $memberName
                : $name;
            $selected[] = tuple(
                $method,
                $this->getResourceRouteName($resource, $method, $options),
                $verbs,
                $uri,
                $action,
            );
        }

        $bindings = $options['model_bindings'] ?? dict[];
        $fields = $options['binding_fields'] ?? null;
        $missing = $options['missing'] ?? null;
        $routes = vec[];
        foreach (
            $selected as list($method, $routeName, $verbs, $uri, $action)
        ) {
            $middleware = $options['middleware_for'][$method] ??
                $options['middleware'] ??
                vec[];
            $route = $this->router
                ->named($verbs, $routeName, $uri, $action, $middleware)
                ->where($options['wheres'] ?? dict[]);
            $excluded = Vec\concat(
                $options['excluded_middleware'] ?? vec[],
                $options['excluded_middleware_for'][$method] ?? vec[],
            );
            if (!C\is_empty($excluded))
                $route = $route->withoutMiddleware(
                    Router::uniqueMiddleware($excluded),
                );
            if ($fields is nonnull || !C\is_empty($bindings)) {
                $routeBindings = dict[];
                $routeFields = $route->bindingFields();
                foreach ($route->parameterNames() as $parameter) {
                    if (C\contains_key($bindings, $parameter))
                        $routeBindings[$parameter] = $bindings[$parameter];
                    if ($fields is nonnull)
                        $routeFields[$parameter] =
                            C\contains_key($fields, $parameter)
                                ? $fields[$parameter]
                                : ($routeFields[$parameter] ?? null);
                }
                $route = $route->bindModels($routeBindings)
                    ->setBindingFields($routeFields);
            }
            if (
                $missing is nonnull &&
                !C\contains(keyset['index', 'create', 'store'], $method)
            )
                $route = $route->missing($missing);
            $routes[] = $route;
        }
        return $routes;
    }

    private function getResourceWildcard(
        string $resource,
        dict<string, string> $parameters,
    ): string {
        $leaf = C\last(Str\split($resource, '.')) as nonnull;
        $parameter = Str\replace(
            $parameters[$leaf] ?? self::$parameterMap[$leaf] ?? 'id',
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

    protected function getShallowName(
        string $name,
        ResourceOptions $options,
    ): string {
        return ($options['shallow'] ?? false)
            ? C\lastx(Str\split($name, '.'))
            : $name;
    }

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
