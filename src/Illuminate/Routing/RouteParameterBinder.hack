namespace Illuminate\Routing;

use namespace HH\Lib\Dict;
use type Hacklar\RouteDomain;
use type Illuminate\Http\Request;

/**
 * Laravel's RouteParameterBinder. Laravel reads the parameters from the
 * compiled path and host regexes; here Route::matchUri() and
 * Route::matchHost() return them. A path or host that does not match
 * binds no parameters, as an unmatched regex does in Laravel.
 * matchedParameters() is the Hack-only half of parameters(): the raw
 * strings, before defaults, which the route keeps as its original
 * parameters.
 */
final class RouteParameterBinder {
    public function __construct(protected Route $route) {}

    // Get the parameters for the route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function parameters(Request $request): dict<string, mixed> {
        return $this->replaceDefaults($this->matchedParameters($request));
    }

    public function matchedParameters(Request $request): dict<string, string> {
        $parameters = $this->bindPathParameters($request);
        if ($this->route->getDomain() is nonnull)
            $parameters = $this->bindHostParameters($request, $parameters);
        return $parameters;
    }

    // Get the parameter matches for the path portion of the URI.
    protected function bindPathParameters(
        Request $request,
    ): dict<string, string> {
        return $this->route->matchUri($request->path) ?? dict[];
    }

    // Extract the parameter list from the host part of the request.
    protected function bindHostParameters(
        Request $request,
        dict<string, string> $parameters,
    ): dict<string, string> {
        $host = $this->route
            ->matchHost(RouteDomain::host($request->schemeAndHttpHost()));
        return Dict\merge($host ?? dict[], $parameters);
    }

    // Replace null parameters with their defaults.
    public function replaceDefaults(
        dict<string, string> $parameters,
    ): dict<string, mixed> {
        $bound = dict[];
        foreach ($parameters as $key => $value)
            $bound[$key] = $value;
        foreach ($this->route->getDefaults() as $key => $value) {
            if (($bound[$key] ?? null) is null) $bound[$key] = $value;
        }
        return $bound;
    }
}
