namespace Illuminate\Routing\Contracts;

use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Route, RouteMiddleware};

// Laravel's ControllerDispatcher contract. Laravel calls the method by name
// with dependencies resolved by reflection; here the route's controller
// action carries a typed closure for the method, and the request is passed
// in rather than resolved from the container.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface ControllerDispatcher {
    // Dispatch a request to a given controller and method.
    public function dispatch(
        Route $route,
        Request $request,
        nonnull $controller,
        string $method,
    ): Awaitable<Response>;

    // Get the middleware for the controller instance.
    public function getMiddleware(
        nonnull $controller,
        string $method,
    ): vec<RouteMiddleware>;
}
