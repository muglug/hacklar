namespace Illuminate\View\Middleware;

use type HackCompat\Handler;
use type Illuminate\Contracts\View\Factory as ViewFactory;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\ViewErrorBag;

// Laravel's ShareErrorsFromSession middleware.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's middleware may be extended. */
class ShareErrorsFromSession {
    // Create a new error binder instance.
    public function __construct(protected ViewFactory $view) {}

    // Handle an incoming request.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        // If the current session has an "errors" variable bound to it, we will share
        // its value with all view instances so the views can easily access errors
        // without having to bind. An empty bag is set when there aren't errors.
        $this->view->share(
            'errors',
            $request->session()->get('errors') ?? new ViewErrorBag(),
        );

        // Putting the errors in the view for every view allows the developer to just
        // assume that some errors are always available, which is convenient since
        // they don't have to continually run checks for the presence of errors.
        return await $next($request);
    }
}
