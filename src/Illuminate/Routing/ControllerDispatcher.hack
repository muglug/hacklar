namespace Illuminate\Routing;

use namespace HH\Lib\Vec;
use type Hacklar\ControllerAction;
use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};

type ControllerMethod<T> = (function(T, Request): Awaitable<Response>);

/**
 * Laravel's ControllerDispatcher. Laravel calls the controller method by
 * name with reflected dependencies; here the route's ControllerAction
 * holds a typed closure over the controller and request.
 */
final class ControllerDispatcher implements Contracts\ControllerDispatcher {
    use FiltersControllerMiddleware;

    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected ?Container $container = null,
    ) {}

    public function dispatch(
        Route $route,
        Request $request,
        nonnull $controller,
        string $_method,
    ): Awaitable<Response> {
        $action = $route->controllerAction();
        invariant(
            $action is ControllerAction,
            'Route %s is not a controller action',
            $route->uri(),
        );
        return $action->call($controller, $request);
    }

    public function getMiddleware(
        nonnull $controller,
        string $method,
    ): vec<RouteMiddleware> {
        if (!($controller is Controller)) return vec[];
        return Vec\map(
            Vec\filter(
                $controller->getMiddleware(),
                $entry ==> !static::methodExcludedByOptions(
                    $method,
                    $entry['options']->options(),
                ),
            ),
            $entry ==> $entry['middleware'],
        );
    }
}
