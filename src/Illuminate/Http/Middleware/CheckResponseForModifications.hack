namespace Illuminate\Http\Middleware;

use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

// Turns the response into a 304 when the request's validators match.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class CheckResponseForModifications {
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $response = await $next($request);
        $response->isNotModified($request);
        return $response;
    }
}
