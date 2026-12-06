namespace Hacklar;

type RouteInfo = shape('method' => string, 'path' => string, 'name' => ?string);

abstract final class RouteRows {
    public static function fromRoutes(
        vec<\Illuminate\Routing\Route> $routes,
    ): vec<RouteInfo> {
        $rows = dict[];
        foreach ($routes as $route) {
            if ($route->isFallback) continue;
            $path = $route->uri();
            foreach ($route->methods() as $method) {
                $rows[$method.' '.$path] = shape(
                    'method' => $method,
                    'path' => $path,
                    'name' => $route->getName(),
                );
            }
        }
        return vec($rows);
    }
}
