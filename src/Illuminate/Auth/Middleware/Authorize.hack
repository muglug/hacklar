namespace Illuminate\Auth\Middleware;

use namespace HH\Lib\Vec;
use type HackCompat\{Handler, Middleware};
use type HackCompat\Auth\AuthorizeArgument;
use type Illuminate\Auth\Access\Gate;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's Authorize middleware. Laravel's model arguments are strings
 * read by rule per request; here models() takes typed AuthorizeArgument
 * references (route parameters, class names or values) and passes the gate
 * their values as a vec, and the constructor takes any typed callback over
 * the request. The gate is asked for the request's principal. The gate throws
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

    // Laravel's handle($request, $next, $ability, ...$models) arguments: the
    // gate receives the models' values in order.
    public static function models(
        Gate<vec<mixed>> $gate,
        AuthorizeArgument ...$models
    ): Authorize<vec<mixed>> {
        return new Authorize(
            $gate,
            $request ==> Vec\map($models, $model ==> $model->resolve($request)),
        );
    }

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
