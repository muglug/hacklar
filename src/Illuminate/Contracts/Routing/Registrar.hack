namespace Illuminate\Contracts\Routing;

use type Illuminate\Routing\{
    ResourceOptions,
    ResourceRegistrationActions,
    Route,
    RouteGroupAttributes,
    RouteHandlerInput,
    Router,
};

/**
 * Laravel's Registrar contract, with the router's typed signatures: an
 * action is a handler, a ControllerAction or a method name in a controller
 * group; a resource takes its typed actions; group attributes are a shape;
 * and binding substitution is async.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface Registrar {
    // Register a new GET route with the router.
    public function get(string $uri, RouteHandlerInput $action): Route;

    // Register a new POST route with the router.
    public function post(string $uri, RouteHandlerInput $action): Route;

    // Register a new PUT route with the router.
    public function put(string $uri, RouteHandlerInput $action): Route;

    // Register a new DELETE route with the router.
    public function delete(string $uri, RouteHandlerInput $action): Route;

    // Register a new PATCH route with the router.
    public function patch(string $uri, RouteHandlerInput $action): Route;

    // Register a new OPTIONS route with the router.
    public function options(string $uri, RouteHandlerInput $action): Route;

    // Register a new route with the given verbs.
    public function match(
        vec<\Hacklar\Method> $methods,
        string $uri,
        RouteHandlerInput $action,
    ): Route;

    // Route a resource to a controller.
    public function resource(
        string $name,
        ?string $path,
        ResourceRegistrationActions $actions,
        ResourceOptions $options = shape(),
    ): vec<Route>;

    // Create a route group with shared attributes.
    public function group(
        RouteGroupAttributes $attributes,
        (function(Router): void) $routes,
    ): void;

    // Substitute the route bindings onto the route.
    public function substituteBindings(Route $route): Awaitable<Route>;

    // Substitute the implicit Eloquent model bindings for the route.
    public function substituteImplicitBindings(Route $route): Awaitable<void>;
}
