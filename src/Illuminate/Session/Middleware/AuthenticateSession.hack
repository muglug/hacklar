namespace Illuminate\Session\Middleware;

use type HackCompat\Handler;
use type Illuminate\Auth\{AuthManager, AuthenticationException, SessionGuard};
use type Illuminate\Contracts\Auth\Authenticatable;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's AuthenticateSession middleware: logs a session out when the
 * user's password changed since the session stored its hash (so changing
 * a password, or logoutOtherDevices(), ends the other sessions). The hash
 * kept in the session is the user's stored password hash, under
 * password_hash_<guard>, as Laravel's fallback format; Laravel's guard
 * can HMAC it for its remember cookie (hashPasswordForCookie), which the
 * session guard here does not have. Laravel also checks the password hash
 * in a remember-me cookie; Hacklar\BrowserAuth's remember cookie carries
 * no password hash, so a recalled session is checked by the session hash
 * alone. The guard is the manager's session guard for the request. The
 * redirectUsing() callback is held by
 * HackCompat\Session\AuthenticateSessionRedirect, as a class with reified
 * type parameters cannot have static properties.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class AuthenticateSession<<<__Enforceable>> reify TUser as Authenticatable>
    implements \Illuminate\Contracts\Session\Middleware\AuthenticatesSessions {
    // Create a new middleware instance.
    public function __construct(protected AuthManager<TUser> $auth) {}

    // Handle an incoming request.
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        if (!$request->hasSession()) return await $next($request);
        $guard = $this->guard($request);
        $password = (await $guard->user($request))?->getAuthPassword();
        if ($password is null || $password === '') return await $next($request);

        $key = $this->sessionKey($request);
        if (!$request->session()->has($key))
            await $this->storePasswordHashInSession($request);
        $stored = $request->session()->get($key);
        if (
            !($stored is string) ||
            !$this->validatePasswordHash($password, $stored)
        )
            await $this->logout($request);

        $response = await $next($request);
        if ((await $guard->user($request)) is nonnull)
            await $this->storePasswordHashInSession($request);
        return $response;
    }

    // Store the user's current password hash in the session.
    protected async function storePasswordHashInSession(
        Request $request,
    ): Awaitable<void> {
        $password = (await $this->guard($request)->user($request))
            ?->getAuthPassword();
        if ($password is null) return;
        $request->session()->put($this->sessionKey($request), $password);
    }

    // Validate the password hash against the stored value.
    protected function validatePasswordHash(
        string $passwordHash,
        string $storedValue,
    ): bool {
        return \hash_equals($passwordHash, $storedValue) === true;
    }

    // Log the user out of the application.
    protected async function logout(Request $request): Awaitable<noreturn> {
        await $this->guard($request)->logoutCurrentDevice($request);
        $request->session()->flush();
        throw new AuthenticationException(
            'Unauthenticated.',
            vec[$this->auth->getDefaultDriver($request)],
            $this->redirectTo($request),
        );
    }

    // Get the guard instance that should be used by the middleware.
    protected function guard(Request $request): SessionGuard<TUser> {
        return $this->auth->sessionGuard(null, $request);
    }

    // Get the path the user should be redirected to when their session is
    // not authenticated.
    protected function redirectTo(Request $request): ?string {
        $callback = \HackCompat\Session\AuthenticateSessionRedirect::$callback;
        return $callback is null ? null : $callback($request);
    }

    // Specify the callback that should be used to generate the redirect
    // path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function redirectUsing(
        (function(Request): ?string) $redirectToCallback,
    ): void {
        \HackCompat\Session\AuthenticateSessionRedirect::$callback =
            $redirectToCallback;
    }

    // Hack-only: the session key holding the password hash.
    private function sessionKey(Request $request): string {
        return 'password_hash_'.$this->auth->getDefaultDriver($request);
    }
}
