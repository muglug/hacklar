namespace Illuminate\Routing;

use type Illuminate\Http\Request;

// Laravel's RouteCollectionInterface. get() returns a list for a method as
// well as for all routes; getRoutesByMethod() keeps the domain-and-URI
// keys Laravel's get($method) returns.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface RouteCollectionInterface {
    // Add a Route instance to the collection.
    public function add(Route $route): Route;

    // Refresh the name look-up table.
    public function refreshNameLookups(): void;

    // Refresh the action look-up table.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function refreshActionLookups(): void;

    // Find the first route matching a given request.
    public function match(Request $request): Route;

    // Get routes from the collection by method.
    public function get(?string $method = null): vec<Route>;

    // Determine if the route collection contains a given named route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasNamedRoute(string $name): bool;

    // Get a route instance by its name.
    public function getByName(string $name): ?Route;

    // Get a route instance by its controller action.
    public function getByAction(string $action): ?Route;

    // Get all of the routes in the collection.
    public function getRoutes(): vec<Route>;

    // Get all of the routes keyed by their HTTP verb / method.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRoutesByMethod(): dict<string, dict<string, Route>>;

    // Get all of the routes keyed by their name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRoutesByName(): dict<string, Route>;
}
