namespace Illuminate\Foundation\Http\Middleware;

use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\{Request, Response};
use type HackCompat\Handler;

final class HandlePrecognitiveRequests {
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $request->acceptPrecognition();
        $response = await $next($request);
        return Precognition::prepareResponse($request, $response);
    }
}
