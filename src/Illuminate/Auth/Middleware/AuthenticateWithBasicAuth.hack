namespace Illuminate\Auth\Middleware;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\{Handler, Middleware};
use type Illuminate\Contracts\Auth\SupportsBasicAuth;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's AuthenticateWithBasicAuth. Laravel's AuthFactory guard is
 * resolved through the given callback, which returns a guard supporting
 * HTTP Basic authentication. Guards here take the request explicitly, and
 * a successful basic() login returns a response carrying the session
 * cookie, whose Set-Cookie lines are copied onto $next's response so the
 * login is persisted. Laravel's static
 * using() returns a middleware string; here it is an instance method
 * returning the middleware closure.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class AuthenticateWithBasicAuth {
    public function __construct(
        private (function(?string): SupportsBasicAuth) $auth,
    ) {}

    public function using(
        ?string $guard = null,
        ?string $field = null,
    ): Middleware {
        return (Request $request, Handler $next) ==>
            $this->handle($request, $next, $guard, $field);
    }

    public async function handle(
        Request $request,
        Handler $next,
        ?string $guard = null,
        ?string $field = null,
    ): Awaitable<Response> {
        $login = await ($this->auth)($guard)
            ->basic(
                $request,
                $field is null || $field === '' ? 'email' : $field,
            );
        $response = await $next($request);
        if ($login is nonnull) {
            $cookies = $login->additionalCookies;
            foreach ($login->headers as $name => $value)
                if (Str\lowercase($name) === 'set-cookie')
                    $cookies = Vec\concat(vec[$value], $cookies);
            if (!C\is_empty($cookies))
                $response->header('Set-Cookie', $cookies, false);
        }
        return $response;
    }
}
