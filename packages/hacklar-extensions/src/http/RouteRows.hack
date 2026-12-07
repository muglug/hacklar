namespace Hacklar;

type RouteInfo = shape(
    'method' => string,
    'path' => string,
    'name' => ?string,
    ?'action' => string,
    ?'domain' => string,
);

abstract final class RouteRows {
    public static function fromRoutes(
        vec<\Illuminate\Routing\Route> $routes,
    ): vec<RouteInfo> {
        $rows = dict[];
        foreach ($routes as $route) {
            if ($route->isFallback) continue;
            $path = $route->uri();
            $domain = $route->getDomain();
            foreach ($route->methods() as $method) {
                $row = shape(
                    'method' => $method,
                    'path' => $path,
                    'name' => $route->getName(),
                );
                if ($route->getControllerClass() is nonnull)
                    $row['action'] = $route->getActionName();
                if ($domain is nonnull) $row['domain'] = $domain;
                $rows[$method.' '.($domain ?? '').$path] = $row;
            }
        }
        return vec($rows);
    }
}
