namespace Illuminate\Routing;

use namespace HH\Lib\Vec;
use type Hacklar\RouteModelBinding;

case type ResourceActionList = string | vec<string>;
type RegisterPendingResource = (function(
    ResourceOptions,
    (function(): void),
): vec<Route>);

<<__Sealed(PendingSingletonResourceRegistration::class)>>
class PendingResourceRegistration {
    use CreatesRegularExpressionRouteConstraints;

    private ?vec<Route> $registered = null;

    public function __construct(
        private RegisterPendingResource $registerRoutes,
        protected ResourceOptions $options,
    ) {}

    public function only(ResourceActionList $methods): this {
        $this->options['only'] = $methods is string ? vec[$methods] : $methods;
        return $this;
    }

    public function except(ResourceActionList $methods): this {
        $this->options['except'] =
            $methods is string ? vec[$methods] : $methods;
        return $this;
    }

    public function names(ResourceNames $names): this {
        $this->options['names'] = $names;
        return $this;
    }

    public function name(string $method, string $name): this {
        $names = $this->options['names'] ?? dict[];
        invariant(
            $names is dict<_, _>,
            'A single route name requires an action-name map',
        );
        $names[$method] = $name;
        $this->options['names'] = $names;
        return $this;
    }

    public function parameters(dict<string, string> $parameters): this {
        $this->options['parameters'] = $parameters;
        return $this;
    }

    public function parameter(string $previous, string $new): this {
        $parameters = $this->options['parameters'] ?? dict[];
        $parameters[$previous] = $new;
        $this->options['parameters'] = $parameters;
        return $this;
    }

    public function middleware(RouteMiddlewareList $middleware): this {
        $entries = $middleware is vec<_> ? $middleware : vec[$middleware];
        $this->options['middleware'] = $entries;
        $perAction = $this->options['middleware_for'] ?? dict[];
        foreach ($perAction as $method => $specific) {
            $perAction[$method] =
                Router::uniqueMiddleware(Vec\concat($specific, $entries));
        }
        $this->options['middleware_for'] = $perAction;
        return $this;
    }

    public function middlewareFor(
        ResourceActionList $methods,
        RouteMiddlewareList $middleware,
    ): this {
        $entries = Router::uniqueMiddleware(Vec\concat(
            $this->options['middleware'] ?? vec[],
            $middleware is vec<_> ? $middleware : vec[$middleware],
        ));
        $perAction = $this->options['middleware_for'] ?? dict[];
        foreach ($methods is string ? vec[$methods] : $methods as $method)
            $perAction[$method] = $entries;
        $this->options['middleware_for'] = $perAction;
        return $this;
    }

    public function withoutMiddleware(RouteMiddlewareList $middleware): this {
        $this->options['excluded_middleware'] = Vec\concat(
            $this->options['excluded_middleware'] ?? vec[],
            $middleware is vec<_> ? $middleware : vec[$middleware],
        );
        return $this;
    }

    public function withoutMiddlewareFor(
        ResourceActionList $methods,
        RouteMiddlewareList $middleware,
    ): this {
        $entries = $middleware is vec<_> ? $middleware : vec[$middleware];
        $perAction = $this->options['excluded_middleware_for'] ?? dict[];
        foreach ($methods is string ? vec[$methods] : $methods as $method)
            $perAction[$method] = $entries;
        $this->options['excluded_middleware_for'] = $perAction;
        return $this;
    }

    <<__Override>>
    public function where(ResourceConstraints $wheres): this {
        $this->options['wheres'] = $wheres;
        return $this;
    }

    // Add metadata to the resource routes.
    public function metadata(RouteMetadata $metadata): this {
        $this->options['metadata'] = RouteGroup::mergeMetadata(
            $this->options['metadata'] ?? dict[],
            $metadata,
        );
        return $this;
    }

    // Allow soft deleted models to be bound by the given actions; by
    // default show, edit and update.
    public function withTrashed(vec<string> $methods = vec[]): this {
        $this->options['trashed'] = $methods;
        return $this;
    }

    public function shallow(bool $shallow = true): this {
        $this->options['shallow'] = $shallow;
        return $this;
    }

    public function bindModels(
        dict<string, RouteModelBinding> $bindings,
    ): this {
        $this->options['model_bindings'] = $bindings;
        return $this;
    }

    public function scoped(dict<string, ?string> $fields = dict[]): this {
        $this->options['binding_fields'] = $fields;
        return $this;
    }

    public function missing(MissingRouteModelHandler $callback): this {
        $this->options['missing'] = $callback;
        return $this;
    }

    public function register(): vec<Route> {
        $registered = $this->registered;
        if ($registered is nonnull) return $registered;

        $registerRoutes = $this->registerRoutes;
        $registered = $registerRoutes(
            $this->options,
            () ==> {
                $this->registered = null;
            },
        );
        $this->registered = $registered;
        return $registered;
    }
}
