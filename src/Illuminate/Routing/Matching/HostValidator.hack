namespace Illuminate\Routing\Matching;

use type Hacklar\RouteDomain;
use type Illuminate\Http\Request;
use type Illuminate\Routing\Route;

final class HostValidator implements ValidatorInterface {
    public function matches(Route $route, Request $request): bool {
        if ($route->getDomain() is null) return true;
        return $route->matchHost(
            RouteDomain::host($request->schemeAndHttpHost()),
        ) is nonnull;
    }
}
