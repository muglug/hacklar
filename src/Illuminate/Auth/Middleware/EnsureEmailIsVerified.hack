namespace Illuminate\Auth\Middleware;
final class EnsureEmailIsVerified {
    public function __construct(
        private (function(string): Awaitable<bool>) $verified,
        private string $notice,
    ) {}

    public async function handle(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $principal = $request->principal;
        if ($principal is null)
            throw new \Hacklar\HttpError(401, 'Authentication required');
        if (await ($this->verified)($principal)) return await $next($request);
        if (
            ($request->method === 'GET' || $request->method === 'HEAD') &&
            $request->prefers(vec['application/json', 'text/html']) ===
                'text/html'
        ) return \Hacklar\BrowserAuth::redirect($request, $this->notice, true);
        throw new \Hacklar\HttpError(403, 'Verify your email address');
    }
}
