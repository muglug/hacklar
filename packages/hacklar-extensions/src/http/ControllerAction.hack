namespace Hacklar;

use type HackCompat\{Handler};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Route, RouteMiddleware};
use type Illuminate\Routing\Controllers\ControllerMiddlewareDefinition;

type DeclaredControllerMiddleware =
    (function(): vec<ControllerMiddlewareDefinition>);
type ControllerResolver = (function(): nonnull);
type ControllerCaller = (function(nonnull, Request): Awaitable<Response>);

/**
 * A controller route action: Laravel's 'Controller@method' action string as
 * a typed value. ControllerActions builds one with a resolver that makes
 * the controller from the container and a caller that runs the method on
 * it; a route resolves the controller once (Route::getController()), reads
 * its middleware, and dispatches to it through ControllerDispatcher. An
 * action built from a bare handler has no controller instance.
 *
 * The controller's Middleware and WithoutMiddleware attributes are read
 * here, when the route is registered.
 */
final class ControllerAction {
    private vec<string> $attributeMiddleware;
    private vec<string> $attributeExclusions;

    public function __construct(
        private classname<nonnull> $controller,
        private string $method,
        private Handler $handler,
        private vec<RouteMiddleware> $middleware,
        private ?DeclaredControllerMiddleware $declaredMiddleware = null,
        private ?ControllerResolver $resolver = null,
        private ?ControllerCaller $caller = null,
    ) {
        $this->attributeMiddleware =
            Route::attributeProvidedControllerMiddleware($controller, $method);
        $this->attributeExclusions =
            Route::attributeProvidedControllerMiddlewareExclusions(
                $controller,
                $method,
            );
    }

    public function controller(): classname<nonnull> {
        return $this->controller;
    }

    public function method(): string {
        return $this->method;
    }

    public function handler(): Handler {
        return $this->handler;
    }

    // Makes the controller, when the action has a resolver.
    public function resolve(): ?nonnull {
        $resolver = $this->resolver;
        return $resolver is null ? null : $resolver();
    }

    // Runs the method on the controller, or the handler when the action
    // has no controller instance.
    public function call(
        ?nonnull $controller,
        Request $request,
    ): Awaitable<Response> {
        $caller = $this->caller;
        if ($caller is null || $controller is null)
            return ($this->handler)($request);
        return $caller($controller, $request);
    }

    // Whether the controller declares its middleware statically
    // (HasMiddleware).
    public function hasStaticMiddleware(): bool {
        return $this->declaredMiddleware is nonnull;
    }

    public function declaredMiddleware(): vec<ControllerMiddlewareDefinition> {
        $provider = $this->declaredMiddleware;
        return $provider is null ? vec[] : $provider();
    }

    public function middleware(): vec<RouteMiddleware> {
        return $this->middleware;
    }

    public function attributeMiddleware(): vec<string> {
        return $this->attributeMiddleware;
    }

    public function attributeExclusions(): vec<string> {
        return $this->attributeExclusions;
    }
}
