namespace Illuminate\Routing;

use type Hacklar\ControllerActions;
use namespace HH\Lib\Vec;
use type HH\Lib\Ref;

/**
 * Laravel's RouteRegistrar: Route::prefix('admin')->middleware(...)
 * ->group(...) and the other fluent attribute builders. Laravel sets the
 * attributes through __call and attribute($key, $value); here each
 * attribute has its own method writing the typed group attributes, and a
 * route registered through the registrar is registered inside a group with
 * those attributes, which is how Laravel merges them into its action.
 * 'namespace' (controller strings), 'can' (middleware strings with
 * parameters) and 'missing' are left out, and Macroable is not ported.
 */
final class RouteRegistrar {
    use CreatesRegularExpressionRouteConstraints;

    protected RouteGroupAttributes $attributes = shape();

    public function __construct(protected Router $router) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAttributes(): RouteGroupAttributes {
        return $this->attributes;
    }

    public function prefix(string $prefix): this {
        $this->attributes['prefix'] = $prefix;
        return $this;
    }

    public function name(string $value): this {
        $this->attributes['as'] = $value;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function as(string $value): this {
        return $this->name($value);
    }

    public function domain(string $value): this {
        $this->attributes['domain'] = $value;
        return $this;
    }

    public function middleware(RouteMiddlewareList $middleware): this {
        $this->attributes['middleware'] =
            $middleware is vec<_> ? $middleware : vec[$middleware];
        return $this;
    }

    public function withoutMiddleware(RouteMiddlewareList $middleware): this {
        $this->attributes['excluded_middleware'] = Vec\concat(
            $this->attributes['excluded_middleware'] ?? vec[],
            $middleware is vec<_> ? $middleware : vec[$middleware],
        );
        return $this;
    }

    // Laravel's can($ability, $models): the group's routes authorize the
    // ability, as Route::can() does; the Authorize middleware carries the
    // models to check.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function can<T>(
        string $ability,
        \Illuminate\Auth\Middleware\Authorize<T> $authorize,
    ): this {
        $this->attributes['middleware'] = Vec\concat(
            $this->attributes['middleware'] ?? vec[],
            vec[$authorize->using($ability)],
        );
        return $this;
    }

    // Laravel's missing($missing): the handler the group's routes use when
    // an implicitly bound model is not found.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function missing(MissingRouteModelHandler $missing): this {
        $this->attributes['missing'] = $missing;
        return $this;
    }

    public function controller(ControllerActions $controller): this {
        $this->attributes['controller'] = $controller;
        return $this;
    }

    <<__Override>>
    public function where(ResourceConstraints $wheres): this {
        $this->attributes['where'] = $wheres;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function metadata(RouteMetadata $metadata): this {
        $this->attributes['metadata'] = RouteGroup::mergeMetadata(
            $this->attributes['metadata'] ?? dict[],
            $metadata,
        );
        return $this;
    }

    public function scopeBindings(): this {
        $this->attributes['scope_bindings'] = true;
        return $this;
    }

    public function withoutScopedBindings(): this {
        $this->attributes['scope_bindings'] = false;
        return $this;
    }

    // Create a route group with shared attributes.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function group((function(Router): void) $callback): this {
        $this->router->group($this->attributes, $callback);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resource(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        return $this->registerWith(
            $router ==> $router->resource($name, $path, $actions, $options),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function apiResource(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): void {
        $this->registerWith($router ==> {
            $router->apiResource($name, $path, $actions, $options);
            return vec[];
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function singleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        return $this->registerWith(
            $router ==> $router->singleton($name, $path, $actions, $options),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function apiSingleton(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route> {
        return $this->registerWith(
            $router ==> $router->apiSingleton($name, $path, $actions, $options),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function get(string $uri, RouteHandlerInput $action): Route {
        return $this->registerRoute(\Hacklar\Method::GET, $uri, $action);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function post(string $uri, RouteHandlerInput $action): Route {
        return $this->registerRoute(\Hacklar\Method::POST, $uri, $action);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function put(string $uri, RouteHandlerInput $action): Route {
        return $this->registerRoute(\Hacklar\Method::PUT, $uri, $action);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function patch(string $uri, RouteHandlerInput $action): Route {
        return $this->registerRoute(\Hacklar\Method::PATCH, $uri, $action);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function delete(string $uri, RouteHandlerInput $action): Route {
        return $this->registerRoute(\Hacklar\Method::DELETE, $uri, $action);
    }

    // Register a new QUERY route with the router.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function query(string $uri, RouteHandlerInput $action): Route {
        return $this->registerRoute(\Hacklar\Method::QUERY, $uri, $action);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function options(string $uri, RouteHandlerInput $action): Route {
        return $this->registerRoute(\Hacklar\Method::OPTIONS, $uri, $action);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function any(string $uri, RouteHandlerInput $action): Route {
        return $this->registerOne($router ==> $router->any($uri, $action));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function match(
        vec<\Hacklar\Method> $methods,
        string $uri,
        RouteHandlerInput $action,
    ): Route {
        return $this->registerOne(
            $router ==> $router->match($methods, $uri, $action),
        );
    }

    protected function registerRoute(
        \Hacklar\Method $method,
        string $uri,
        RouteHandlerInput $action,
    ): Route {
        return $this->registerOne(
            $router ==> $router->addRoute($method, $uri, $action),
        );
    }

    private function registerOne((function(Router): Route) $register): Route {
        $route = new Ref<?Route>(null);
        $this->router->group(
            $this->attributes,
            $router ==> {
                $route->value = $register($router);
            },
        );
        $registered = $route->value as nonnull;
        // Laravel merges the attributes into the route's action, where 'as'
        // is the route's name, so an unnamed route takes the registrar's.
        if (
            ($this->attributes['as'] ?? '') !== '' &&
            $registered->getName() is null
        ) {
            $registered->name('');
        }
        return $registered;
    }

    private function registerWith(
        (function(Router): vec<Route>) $register,
    ): vec<Route> {
        $routes = new Ref<vec<Route>>(vec[]);
        $this->router->group(
            $this->attributes,
            $router ==> {
                $routes->value = $register($router);
            },
        );
        return $routes->value;
    }
}
