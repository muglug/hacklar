namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict};
use type Illuminate\Contracts\Routing\ResponseFactory;
use type Illuminate\Contracts\View\ViewData;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's ViewController, the action of Route::view(). Laravel's
 * __invoke(...$args) reads the view, data, status and headers from the
 * route defaults, spread by name with the route parameters; Hack has no
 * named spread, so invoke() takes them as typed arguments and reads the
 * route parameters from the request's route. As in Laravel, the route
 * parameters (other than view, data, status and headers) are merged over
 * the data. callAction() is left out: Hack cannot call a method by name.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's controller may be extended. */
class ViewController extends Controller {
    public function __construct(protected ResponseFactory $response) {}

    // Render the view as the response.
    public function invoke(
        Request $request,
        string $view,
        ViewData $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Awaitable<Response> {
        $parameters = Dict\filter_keys(
            $request->route()?->parametersWithoutNulls() ?? dict[],
            $key ==>
                !C\contains(vec['view', 'data', 'status', 'headers'], $key),
        );
        return $this->response->view(
            $view,
            Dict\merge(
                $data is dict<_, _> ? $data : $data->toArray(),
                $parameters,
            ),
            $status,
            $headers,
        );
    }
}
