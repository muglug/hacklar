namespace Illuminate\Auth\Middleware;

/**
 * The notice is a path rather than a route name. Laravel's static
 * redirectTo() returns a middleware string; here it is an instance method
 * returning the middleware closure for another notice path.
 */
final class EnsureEmailIsVerified {
    public function __construct(
        private (function(string): Awaitable<bool>) $verified,
        private string $notice,
    ) {}

    public function redirectTo(string $route): \HackCompat\Middleware {
        return (
            \Illuminate\Http\Request $request,
            \HackCompat\Handler $next,
        ) ==> $this->handle($request, $next, $route);
    }

    public async function handle(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
        ?string $redirectToRoute = null,
    ): Awaitable<\Illuminate\Http\Response> {
        $principal = $request->principal;
        if ($principal is null)
            throw new \Hacklar\HttpError(401, 'Authentication required');
        if (await ($this->verified)($principal)) return await $next($request);
        if (
            ($request->method === 'GET' || $request->method === 'HEAD') &&
            $request->prefers(vec['application/json', 'text/html']) ===
                'text/html'
        )
            return \Hacklar\BrowserAuth::redirect(
                $request,
                $redirectToRoute ?? $this->notice,
                true,
            );
        throw new \Hacklar\HttpError(403, 'Verify your email address');
    }
}
