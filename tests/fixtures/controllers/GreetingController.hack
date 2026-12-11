namespace TestControllers;

use type Illuminate\Http\{RedirectResponse, Request, Response};

// A controller whose public request methods become actions, and whose
// constructor the registry fills from the container.
final class GreetingController {
    public function __construct(private Greeting $greeting) {}

    public function index(): Response {
        return new Response($this->greeting->word, 200);
    }

    /* HAKANA_IGNORE[UnnecessaryAsyncAnnotation] Covers an awaitable action. */
    public async function show(Request $request): Awaitable<Response> {
        return new Response(
            $this->greeting->word.
            ' '.
            (string)$request->route()?->parameter('name'),
            200,
        );
    }

    public function leave(Request $_request): RedirectResponse {
        return new RedirectResponse('/bye');
    }

    // Not an action: it takes something other than the request.
    public function format(string $name): string {
        return $this->greeting->word.' '.$name;
    }
}
