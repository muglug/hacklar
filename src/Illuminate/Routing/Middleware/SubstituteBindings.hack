namespace Illuminate\Routing\Middleware;

use namespace HH\Lib\C;
use type HackCompat\{Handler, Middleware};
use type Illuminate\Contracts\Routing\Registrar;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{ImplicitRouteBinding, Route};

/**
 * Laravel's SubstituteBindings middleware: the router's explicit bindings,
 * then the implicit model bindings, with the route's missing() handler for
 * an absent model. A route substitutes its bindings itself before its
 * action when this middleware is not in its stack (Route::run), so
 * listing it only moves the substitution earlier; a route substitutes
 * once.
 */
final class SubstituteBindings {
    public function __construct(protected Registrar $router) {}

    // As a middleware entry for a route or group.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function middleware(): Middleware {
        return (Request $request, Handler $next) ==>
            $this->handle($request, $next);
    }

    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $route = $request->route();
        if ($route is nonnull && !$route->bindingsSubstituted()) {
            $route->markBindingsSubstituted();
            try {
                await $this->router->substituteBindings($route);
                await $this->router->substituteImplicitBindings($route);
            } catch (ModelNotFoundException $exception) {
                $missing = $route->getMissing();
                if ($missing is nonnull)
                    return await $missing($request, $exception);
                throw $exception;
            }
        }
        return await $next($request);
    }

    // Substitutes a route's bindings through its own router; the missing()
    // response when a model is absent, otherwise null.
    public static async function substitute(
        Route $route,
        Request $request,
    ): Awaitable<?Response> {
        $route->markBindingsSubstituted();
        $router = $route->getRouter();
        try {
            if ($router is nonnull) {
                await $router->substituteBindings($route);
                await $router->substituteImplicitBindings($route);
            } else if (!C\is_empty($route->modelBindings())) {
                await ImplicitRouteBinding::resolveForRoute($route);
            }
        } catch (ModelNotFoundException $exception) {
            $missing = $route->getMissing();
            if ($missing is null) throw $exception;
            return await $missing($request, $exception);
        }
        return null;
    }
}
