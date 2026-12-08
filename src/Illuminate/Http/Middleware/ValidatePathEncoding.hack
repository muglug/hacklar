namespace Illuminate\Http\Middleware;

use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

final class ValidatePathEncoding {
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $decodedPath = \rawurldecode($request->path());
        if (!\mb_check_encoding($decodedPath, 'UTF-8'))
            throw new \Illuminate\Http\Exceptions\MalformedUrlException();
        return await $next($request);
    }
}
