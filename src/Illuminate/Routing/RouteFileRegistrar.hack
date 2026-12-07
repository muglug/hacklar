namespace Illuminate\Routing;

use type Illuminate\Container\Container;

type RouteFileLoader = (function(Router, Container): void);
case type RouteFileLoaders = RouteFileLoader | vec<RouteFileLoader>;

final class RouteFileRegistrar {
    public function __construct(private Router $router) {}

    public function register(
        RouteFileLoader $routes,
        Container $services,
    ): void {
        $this->router->loadRoutes($router ==> $routes($router, $services));
    }
}
