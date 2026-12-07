namespace Illuminate\Cookie\Middleware;

use type Illuminate\Cookie\CookieJar;
use type Illuminate\Http\{Request, Response};

// Adds the jar's queued cookies to every response.
final class AddQueuedCookiesToResponse {
    public function __construct(protected CookieJar $cookies) {}

    public async function handle(
        Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<Response> {
        $response = await $next($request);
        foreach ($this->cookies->getQueuedCookies() as $cookie)
            $response->cookie($cookie);
        return $response;
    }
}
