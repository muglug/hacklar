namespace Illuminate\Foundation\Http\Middleware;

use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's InvokeDeferredCallbacks: runs the request's deferred
 * callbacks after the response is sent, only for successful (below 400)
 * responses. The deferred callbacks belong to the request here, and the
 * HTTP kernel runs whatever is left of them on terminate, so this
 * middleware drops the callbacks of a failed response. Deferred
 * callbacks here have no "always" flag; a callback that must run anyway
 * goes on the request's after-response callbacks.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's middleware. */
class InvokeDeferredCallbacks implements \Hacklar\TerminableMiddleware {
    // Handle the incoming request.
    public function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        return $next($request);
    }

    // Invoke the deferred callbacks.
    public async function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        $successful = $response->status < 400;
        await $request->deferred->invokeWhen(($_key, $_work) ==> $successful);
        if (!$successful)
            $request->deferred =
                new \Illuminate\Support\Defer\DeferredCallbackCollection();
    }
}
