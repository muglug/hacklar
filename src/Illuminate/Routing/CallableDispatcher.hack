namespace Illuminate\Routing;

use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's CallableDispatcher. Laravel resolves the closure's parameters
 * from the route and container by reflection (ResolvesRouteDependencies);
 * a Hack route action takes the request, which reads its parameters from
 * the route.
 */
final class CallableDispatcher implements Contracts\CallableDispatcher {
    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected ?Container $container = null,
    ) {}

    public function dispatch(
        Route $_route,
        Request $request,
        \HackCompat\Handler $callable,
    ): Awaitable<Response> {
        return $callable($request);
    }
}
