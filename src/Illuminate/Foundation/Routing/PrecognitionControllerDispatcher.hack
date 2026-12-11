namespace Illuminate\Foundation\Routing;

use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{ControllerDispatcher, Route, RouteMiddleware};

/**
 * Laravel's PrecognitionControllerDispatcher: answers a precognitive
 * request to a controller route with Precognition's 204 success, after
 * checking that the controller method exists, without calling it.
 * Route::run() uses it for precognitive requests (where Laravel's
 * HandlePrecognitiveRequests binds it in the container). The Hack
 * ControllerDispatcher is final, so this implements the contract and
 * takes the controller middleware from a ControllerDispatcher.
 */
final class PrecognitionControllerDispatcher
    implements \Illuminate\Routing\Contracts\ControllerDispatcher {
    // Create a new dispatcher instance, as Laravel's ControllerDispatcher does.
    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected ?\Illuminate\Container\Container $container = null,
    ) {}

    // Dispatch a request to a given controller and method.
    public async function dispatch(
        Route $_route,
        Request $_request,
        nonnull $controller,
        string $method,
    ): Awaitable<Response> {
        $this->ensureMethodExists($controller, $method);
        return \Illuminate\Foundation\Precognition::success();
    }

    // Get the middleware for the controller instance.
    public function getMiddleware(
        nonnull $controller,
        string $method,
    ): vec<RouteMiddleware> {
        return
            (new ControllerDispatcher())->getMiddleware($controller, $method);
    }

    // Ensure that the given method exists on the controller.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function ensureMethodExists(
        nonnull $controller,
        string $method,
    ): this {
        if (\method_exists($controller, $method)) return $this;
        $class = \get_class($controller);
        throw new \RuntimeException(
            'Attempting to predict the outcome of the ['.
            $class.
            '::'.
            $method.
            '()] method but the method is not defined.',
        );
    }
}
