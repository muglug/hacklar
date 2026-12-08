namespace Illuminate\Auth\Middleware;

use type HackCompat\{Handler, Middleware};
use type Illuminate\Auth\Access\Gate;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's Authorize middleware. Laravel's model arguments are route
 * parameter names or class names resolved per request; here the gate's
 * typed arguments come from a callback over the request, and the gate is
 * asked for the request's principal. The gate throws
 * AuthorizationException, which the exception handler renders. Laravel's
 * static using() returns a middleware string; here it is an instance
 * method returning the middleware closure.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Authorize<T> {
    public function __construct(
        protected Gate<T> $gate,
        protected (function(Request): T) $arguments,
    ) {}

    public function using(string $ability): Middleware {
        return (Request $request, Handler $next) ==>
            $this->handle($request, $next, $ability);
    }

    public async function handle(
        Request $request,
        Handler $next,
        string $ability,
    ): Awaitable<Response> {
        $this->gate
            ->forUser($request->principal)
            ->authorize($ability, $this->getGateArguments($request));
        return await $next($request);
    }

    // The arguments parameter for the gate.
    protected function getGateArguments(Request $request): T {
        return ($this->arguments)($request);
    }
}
