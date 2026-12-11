namespace Illuminate\Foundation\Routing;

use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Route;

/**
 * Laravel's PrecognitionCallableDispatcher: answers a precognitive request
 * to a closure route with Precognition's 204 success without running the
 * closure. Route::run() uses it for precognitive requests (where Laravel's
 * HandlePrecognitiveRequests binds it in the container); Laravel resolves
 * the closure's parameters first, which a Hack closure route reads from
 * the request instead. It implements the CallableDispatcher contract, as
 * the Hack CallableDispatcher is final.
 */
final class PrecognitionCallableDispatcher
    implements \Illuminate\Routing\Contracts\CallableDispatcher {
    // Create a new dispatcher instance, as Laravel's CallableDispatcher does.
    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected ?\Illuminate\Container\Container $container = null,
    ) {}

    // Dispatch a request to a given callable.
    public async function dispatch(
        Route $_route,
        Request $_request,
        \HackCompat\Handler $_callable,
    ): Awaitable<Response> {
        return \Illuminate\Foundation\Precognition::success();
    }
}
