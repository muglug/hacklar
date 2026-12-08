namespace Illuminate\Routing\Matching;

use type Illuminate\Http\Request;
use type Illuminate\Routing\Route;

// Laravel matches the compiled path regex, which includes the route's
// where() constraints; here Route::matchUri() matches the path segments
// and checks the constraints.
final class UriValidator implements ValidatorInterface {
    public function matches(Route $route, Request $request): bool {
        return $route->matchUri($request->path) is nonnull;
    }
}
