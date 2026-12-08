namespace Illuminate\Routing\Contracts;

use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Route;

// Laravel's CallableDispatcher contract; the route action is a typed
// request handler, so the request is passed to it rather than parameters
// resolved by reflection.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface CallableDispatcher {
    // Dispatch a request to a given callable.
    public function dispatch(
        Route $route,
        Request $request,
        \HackCompat\Handler $callable,
    ): Awaitable<Response>;
}
