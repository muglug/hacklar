namespace Illuminate\Http\Middleware;

use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class FrameGuard {
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $response = await $next($request);
        $response->header('X-Frame-Options', 'SAMEORIGIN', false);
        return $response;
    }
}
