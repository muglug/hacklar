namespace Illuminate\Auth\Middleware;

use type Hacklar\{BrowserAuth};
use type HackCompat\{Handler, Middleware};
use type Illuminate\Contracts\Auth\Factory;
use type Illuminate\Http\{Request, Response};

type AuthRedirect = (function(Request): ?string);

/**
 * Laravel throws AuthenticationException from unauthenticated(); here it
 * returns the redirect or 401 response, and authenticate() reports whether
 * a guard passed. Laravel's static using() returns a middleware string;
 * here it is an instance method returning the middleware closure. The
 * response does not depend on which guards were tried, so
 * unauthenticated() takes only the request.
 */
final class Authenticate<TUser as nonnull>
    implements \Illuminate\Contracts\Auth\Middleware\AuthenticatesRequests {
    private static ?AuthRedirect $redirectToCallback = null;

    public function __construct(
        private Factory<TUser> $auth,
        private ?AuthRedirect $redirectTo = null,
    ) {}

    public function using(string $guard, string ...$others): Middleware {
        return (Request $request, Handler $next) ==>
            $this->handle($request, $next, $guard, ...$others);
    }

    public async function handle(
        Request $request,
        Handler $next,
        string ...$guards
    ): Awaitable<Response> {
        $names = vec[];
        foreach ($guards as $guard)
            $names[] = $guard;
        if (await $this->authenticate($request, $names))
            return await $next($request);
        return $this->unauthenticated($request);
    }

    protected async function authenticate(
        Request $request,
        vec<?string> $guards,
    ): Awaitable<bool> {
        foreach ($guards === vec[] ? vec[null] : $guards as $name) {
            if (await $this->auth->guard($name, $request)->check($request)) {
                $this->auth->shouldUse($request, $name);
                return true;
            }
        }
        return false;
    }

    protected function unauthenticated(Request $request): Response {
        return BrowserAuth::unauthenticated(
            $request,
            $request->expectsJson() ? null : $this->redirectTo($request),
        );
    }

    protected function redirectTo(Request $request): ?string {
        $redirect = $this->redirectTo ?? self::$redirectToCallback;
        return $redirect is nonnull ? $redirect($request) : null;
    }

    public static function redirectUsing(
        ?AuthRedirect $redirectToCallback,
    ): void {
        self::$redirectToCallback = $redirectToCallback;
    }
}
