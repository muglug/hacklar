namespace Illuminate\Routing;

use namespace HH\Lib\{C, Regex, Str};
use type Lara\Method;

type ResourceActions = shape(
    ?'index' => \Lara\Handler,
    ?'create' => \Lara\Handler,
    ?'store' => \Lara\Handler,
    ?'show' => \Lara\Handler,
    ?'edit' => \Lara\Handler,
    ?'update' => \Lara\Handler,
    ?'destroy' => \Lara\Handler,
);

case type ResourceNames = string | dict<string, string>;
// The creatable and destroyable flags apply to singleton registrations.
type ResourceOptions = shape(
    ?'only' => vec<string>,
    ?'except' => vec<string>,
    ?'names' => ResourceNames,
    ?'as' => string,
    ?'parameters' => dict<string, string>,
    ?'middleware' => vec<RouteMiddleware>,
    ?'creatable' => bool,
    ?'destroyable' => bool,
);

final class ResourceRegistrar {
    public function __construct(private Router $router) {}

    public function register(
        string $name,
        string $path,
        ResourceActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        $base = self::basePath($name, $path);
        $collection = $base === '' ? '/' : $base;
        $parameter =
            $this->getResourceWildcard($name, $options['parameters'] ?? dict[]);
        $item = $base.'/{'.$parameter.'}';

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
                $base.'/create',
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
                $item.'/edit',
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
        return $this->registerDefinitions($name, $definitions, $options);
    }

    public function singleton(
        string $name,
        string $path,
        ResourceActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        $base = self::basePath($name, $path);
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
                $base.'/edit',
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
                $base.'/create',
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
        vec<(string, vec<Method>, string, ?\Lara\Handler)> $definitions,
        ResourceOptions $options,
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
            $selected[] = tuple(
                $this->getResourceRouteName($name, $method, $options),
                $verbs,
                $uri,
                $action,
            );
        }

        $middleware = $options['middleware'] ?? vec[];
        $routes = vec[];
        foreach ($selected as list($routeName, $verbs, $uri, $action)) {
            $routes[] = $this->router
                ->named($verbs, $routeName, $uri, $action, $middleware);
        }
        return $routes;
    }

    private function getResourceWildcard(
        string $resource,
        dict<string, string> $parameters,
    ): string {
        $leaf = C\last(Str\split($resource, '.')) as nonnull;
        $parameter = Str\replace($parameters[$leaf] ?? 'id', '-', '_');
        invariant(
            Regex\matches($parameter, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
            'Invalid resource parameter %s',
            $parameter,
        );
        return $parameter;
    }

    private function getResourceRouteName(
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
