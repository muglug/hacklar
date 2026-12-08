namespace Illuminate\Routing\Matching;

use type Illuminate\Http\Request;
use type Illuminate\Routing\Route;

final class SchemeValidator implements ValidatorInterface {
    public function matches(Route $route, Request $request): bool {
        if ($route->httpOnly()) return !$request->secure();
        if ($route->secure()) return $request->secure();
        return true;
    }
}
