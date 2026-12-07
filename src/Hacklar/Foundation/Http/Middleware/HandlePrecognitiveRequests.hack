namespace Hacklar\Foundation\Http\Middleware;

use type Hacklar\Foundation\Precognition;
use type Hacklar\Http\{Request, Response};
use type Hacklar\Handler;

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
