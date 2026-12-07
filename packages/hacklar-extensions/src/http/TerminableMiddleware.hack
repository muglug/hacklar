namespace Hacklar;

use type HackCompat\{Handler};

use type Illuminate\Http\{Request, Response};

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications supply their own terminable middleware. */
interface TerminableMiddleware {
    public function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response>;

    public function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void>;
}
