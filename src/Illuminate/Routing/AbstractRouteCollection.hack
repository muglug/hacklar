namespace Illuminate\Routing;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's AbstractRouteCollection. NotFoundHttpException and
 * MethodNotAllowedHttpException are Hacklar\HttpError with status 404 and
 * 405; the 405 carries the Allow header, which the router renders. A
 * matched route is bound as a copy, so the registered route keeps no
 * request's parameters or controller. Laravel's compile(), dumper() and
 * toSymfonyRouteCollection() build Symfony's compiled URL matcher for
 * route caching, which has no Hack counterpart; they are left out with
 * CompiledRouteCollection.
 */
abstract class AbstractRouteCollection
    implements \Countable, \IteratorAggregate<Route>, RouteCollectionInterface {
    const vec<string> VERBS = vec[
        'GET',
        'HEAD',
        'POST',
        'PUT',
        'PATCH',
        'DELETE',
        'OPTIONS',
        'QUERY',
    ];

    // Handle the matched route.
    protected function handleMatchedRoute(
        Request $request,
        ?Route $route,
    ): Route {
        if ($route is nonnull) {
            $bound = clone $route;
            $bound->flushController();
            return $bound->bind($request);
        }

        // If no route was found we will now check if a matching route is specified by
        // another HTTP verb. If it is we will need to throw a MethodNotAllowed and
        // inform the user agent of which HTTP verb it should use for this route.
        $others = $this->checkForAlternateVerbs($request);

        if (C\count($others) > 0) {
            return $this->getRouteForMethods($request, $others);
        }

        throw new \Hacklar\HttpError(404, 'Not found');
    }

    // Determine if any routes match on another HTTP verb.
    protected function checkForAlternateVerbs(Request $request): vec<string> {
        $method = $request->method();
        return Vec\filter(
            self::VERBS,
            $verb ==> $verb !== $method &&
                $this->matchAgainstRoutes($this->get($verb), $request, false)
                    is nonnull,
        );
    }

    // Determine if a route in the array matches the request.
    protected function matchAgainstRoutes(
        vec<Route> $routes,
        Request $request,
        bool $includingMethod = true,
    ): ?Route {
        $fallbackRoute = null;

        foreach ($routes as $route) {
            if ($route->matches($request, $includingMethod)) {
                if ($route->isFallback) {
                    $fallbackRoute ??= $route;

                    continue;
                }

                return $route;
            }
        }

        return $fallbackRoute;
    }

    // Get a route (if necessary) that responds when other available methods
    // are present.
    protected function getRouteForMethods(
        Request $request,
        vec<string> $methods,
    ): Route {
        if ($request->method() === 'OPTIONS') {
            $allow = Str\join($methods, ', ');
            return (
                new Route(
                    vec[\Hacklar\Method::OPTIONS],
                    $request->path(),
                    async $_ ==> new Response('', 200, dict['Allow' => $allow]),
                )
            )->bind($request);
        }

        $this->requestMethodNotAllowed($request, $methods, $request->method());
    }

    // Throw a method not allowed HTTP exception.
    protected function requestMethodNotAllowed(
        Request $request,
        vec<string> $others,
        string $method,
    ): noreturn {
        throw new \Hacklar\HttpError(
            405,
            Str\format(
                'The %s method is not supported for route %s. Supported methods: %s.',
                $method,
                $request->path(),
                Str\join($others, ', '),
            ),
            dict['Allow' => Str\join($others, ', ')],
        );
    }

    // Get an iterator for the items.
    public function getIterator(): Iterator<Route> {
        foreach ($this->getRoutes() as $route)
            yield $route;
    }

    // Count the number of items in the collection.
    public function count(): int {
        return C\count($this->getRoutes());
    }
}
