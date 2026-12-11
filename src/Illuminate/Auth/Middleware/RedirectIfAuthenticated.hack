namespace Illuminate\Auth\Middleware;

use namespace HH\Lib\C;
use type HackCompat\{Handler, Middleware};
use type Illuminate\Contracts\Auth\Factory;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;

/**
 * Sends signed-in users away from guest-only routes. Laravel's static
 * using() returns a middleware string; here it is an instance method
 * returning the middleware closure. Pass the router so the default
 * destination can find a dashboard or home route.
 */
final class RedirectIfAuthenticated<
    TUser as \Illuminate\Contracts\Auth\Authenticatable,
> {
    private static ?AuthRedirect $redirectToCallback = null;

    public function __construct(
        private Factory<TUser> $auth,
        private ?Router $router = null,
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
        $names = vec<?string>[];
        foreach ($guards as $guard)
            $names[] = $guard;
        foreach ($names === vec[] ? vec[null] : $names as $name) {
            if (await $this->auth->guard($name, $request)->check($request))
                return new \Illuminate\Http\RedirectResponse(
                    $this->redirectTo($request) ?? '/',
                    302,
                );
        }
        return await $next($request);
    }

    protected function redirectTo(Request $request): ?string {
        $callback = self::$redirectToCallback;
        return $callback is nonnull
            ? $callback($request)
            : $this->defaultRedirectUri();
    }

    protected function defaultRedirectUri(): string {
        $router = $this->router;
        if ($router is null) return '/';
        foreach (vec['dashboard', 'home'] as $name)
            if ($router->has($name)) return $router->url($name, dict[]);
        foreach (vec['dashboard', 'home'] as $uri)
            if (
                C\any(
                    $router->getRoutes()->getRoutes(),
                    $route ==> $route->uri() === '/'.$uri &&
                        C\contains($route->methods(), \Hacklar\Method::GET),
                )
            ) return '/'.$uri;
        return '/';
    }

    public static function redirectUsing(
        ?AuthRedirect $redirectToCallback,
    ): void {
        self::$redirectToCallback = $redirectToCallback;
    }
}
