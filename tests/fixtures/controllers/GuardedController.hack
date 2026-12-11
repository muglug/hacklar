namespace TestControllers;

use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Controllers\{
    ControllerMiddlewareDefinition,
    HasMiddleware,
};

// A controller that declares its middleware.
final class GuardedController implements HasMiddleware {
    public static function middleware(): vec<ControllerMiddlewareDefinition> {
        return vec[];
    }

    /* HAKANA_IGNORE[UnnecessaryAsyncAnnotation] Covers an awaitable action. */
    public async function secret(Request $_request): Awaitable<Response> {
        return new Response('secret', 200);
    }
}
