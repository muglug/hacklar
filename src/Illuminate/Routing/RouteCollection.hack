namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Http\Request;

/**
 * Laravel's RouteCollection, with its domain-first ordering. Differences:
 * - A route registered again for the same method and domain-and-URI
 *   replaces the earlier one for that method only, so getRoutes() lists
 *   each route object still registered for some method, rather than
 *   Laravel's list keyed by the joined methods.
 * - getRoutes() lists fallback routes last, domain fallbacks first.
 * - The name look-up keeps the last route registered under a name, and
 *   getByName() also finds a name given fluently after registration
 *   without refreshNameLookups(); getByAction() searches the registered
 *   routes, so refreshActionLookups() has nothing to rebuild.
 * - toSymfonyRouteCollection() and toCompiledRouteCollection() are left
 *   out with route caching.
 */
final class RouteCollection extends AbstractRouteCollection {
    // The routes keyed by method, then by domain and URI.
    protected dict<string, dict<string, Route>> $routes = dict[];

    // Domain routes keyed by method, used to maintain domain-first ordering.
    protected dict<string, dict<string, Route>> $domainRoutes = dict[];

    // The routes keyed by method and domain-and-URI, in registration order.
    protected dict<string, Route> $allRoutes = dict[];

    // Domain routes in the flattened array, used to maintain domain-first
    // ordering.
    protected dict<string, Route> $allDomainRoutes = dict[];

    // A look-up table of routes by their names.
    protected dict<string, Route> $nameList = dict[];

    // Add a Route instance to the collection.
    public function add(Route $route): Route {
        $this->addToCollections($route);

        $this->addLookups($route);

        return $route;
    }

    // Add the given route to the arrays of routes.
    protected function addToCollections(Route $route): void {
        $domainAndUri = ($route->getDomain() ?? '').$route->uri();
        foreach ($route->methods() as $method) {
            $allRoutesKey = $method.' '.$domainAndUri;
            if ($route->getDomain() is nonnull) {
                $this->allDomainRoutes[$allRoutesKey] = $route;
                $routes = $this->domainRoutes[$method] ?? dict[];
                $routes[$domainAndUri] = $route;
                $this->domainRoutes[$method] = $routes;
            } else {
                $this->allRoutes[$allRoutesKey] = $route;
                $routes = $this->routes[$method] ?? dict[];
                $routes[$domainAndUri] = $route;
                $this->routes[$method] = $routes;
            }
        }
    }

    // Add the route to any look-up tables if necessary.
    protected function addLookups(Route $route): void {
        $name = $route->getName();
        if ($name is nonnull) $this->nameList[$name] = $route;
    }

    // Refresh the name look-up table.
    public function refreshNameLookups(): void {
        $this->nameList = dict[];

        foreach ($this->getRoutes() as $route) {
            $this->addLookups($route);
        }
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function refreshActionLookups(): void {}

    // Find the first route matching a given request.
    public function match(Request $request): Route {
        $routes = $this->get($request->method());

        // First, we will see if we can find a matching route for this current request
        // method. If we can, great, we can just return it so that it can be called
        // by the consumer. Otherwise we will check for routes with another verb.
        $route = $this->matchAgainstRoutes($routes, $request);

        return $this->handleMatchedRoute($request, $route);
    }

    // Get routes from the collection by method.
    public function get(?string $method = null): vec<Route> {
        if ($method is null) return $this->getRoutes();
        return Vec\concat(
            vec($this->domainRoutes[$method] ?? dict[]),
            vec($this->routes[$method] ?? dict[]),
        );
    }

    // The route registered for the method at the domain and URI.
    public function getRoute(string $method, string $domainAndUri): ?Route {
        return $this->domainRoutes[$method][$domainAndUri] ??
            $this->routes[$method][$domainAndUri] ??
            null;
    }

    // Determine if the route collection contains a given named route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasNamedRoute(string $name): bool {
        return $this->getByName($name) is nonnull;
    }

    // Get a route instance by its name.
    public function getByName(string $name): ?Route {
        $named = $this->nameList[$name] ?? null;
        if ($named is nonnull && $named->getName() === $name) return $named;
        foreach (Vec\reverse($this->getRoutes()) as $route) {
            if ($route->getName() === $name) return $route;
        }
        return null;
    }

    // Get a route instance by its controller action.
    public function getByAction(string $action): ?Route {
        $action = Str\trim($action, '\\');
        return C\find(
            $this->getRoutes(),
            $route ==> $route->isControllerAction() &&
                $route->getActionName() === $action,
        );
    }

    // Get all of the routes in the collection.
    public function getRoutes(): vec<Route> {
        $routes = vec[];
        $fallbacks = vec[];
        $seen = keyset[];
        foreach (vec[$this->allDomainRoutes, $this->allRoutes] as $registered) {
            foreach ($registered as $route) {
                $identity = \spl_object_hash($route) as string;
                if (C\contains_key($seen, $identity)) continue;
                $seen[] = $identity;
                if ($route->isFallback) $fallbacks[] = $route;
                else $routes[] = $route;
            }
        }
        return Vec\concat($routes, $fallbacks);
    }

    // Get all of the routes keyed by their HTTP verb / method.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRoutesByMethod(): dict<string, dict<string, Route>> {
        $result = $this->domainRoutes;

        foreach ($this->routes as $method => $routes) {
            $result[$method] = Dict\merge($result[$method] ?? dict[], $routes);
        }

        return $result;
    }

    // Get all of the routes keyed by their name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRoutesByName(): dict<string, Route> {
        $this->refreshNameLookups();
        return $this->nameList;
    }
}
