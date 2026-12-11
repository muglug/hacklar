namespace Illuminate\Foundation\Http\Middleware;

use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\{Request, Response};
use type HackCompat\Handler;

final class HandlePrecognitiveRequests {
    // Create a new middleware instance.
    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected ?\Illuminate\Container\Container $container = null,
    ) {}

    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $this->prepareForPrecognition($request);
        $response = await $next($request);
        return $this->appendVaryHeader($request, $response);
    }

    // Marks the request as handled here, and precognitive when it asks to be.
    // Laravel also swaps the route dispatchers; validation hooks read the
    // request's precognitive flag instead.
    protected function prepareForPrecognition(Request $request): void {
        $request->acceptPrecognition();
    }

    // Adds Precognition to Vary, and the Precognition header to responses
    // for precognitive requests.
    protected function appendVaryHeader(
        Request $request,
        Response $response,
    ): Response {
        return Precognition::prepareResponse($request, $response);
    }
}
