namespace Illuminate\Routing\Matching;

use type Illuminate\Http\Request;
use type Illuminate\Routing\Route;

interface ValidatorInterface {
    // Validate a given rule against a route and request.
    public function matches(Route $route, Request $request): bool;
}
