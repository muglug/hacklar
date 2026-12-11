namespace Illuminate\Routing;

use namespace HH\Lib\C;
use type Hacklar\{MiddlewareReference};
use type HackCompat\{MiddlewareEntry};

case type RouteMiddleware = MiddlewareEntry | MiddlewareReference;
case type RouteMiddlewareList = RouteMiddleware | vec<RouteMiddleware>;

abstract final class MiddlewareNameResolver {
    public static function resolve(
        RouteMiddleware $name,
        dict<string, MiddlewareEntry> $map,
        dict<string, vec<RouteMiddleware>> $middlewareGroups,
    ): vec<MiddlewareEntry> {
        return self::resolveEntry($name, $map, $middlewareGroups, keyset[]);
    }

    private static function resolveEntry(
        RouteMiddleware $entry,
        dict<string, MiddlewareEntry> $map,
        dict<string, vec<RouteMiddleware>> $groups,
        keyset<string> $parents,
    ): vec<MiddlewareEntry> {
        if (!($entry is MiddlewareReference)) return vec[$entry];
        $name = $entry->name();
        if ($entry->isGroup())
            return self::parseMiddlewareGroup($name, $map, $groups, $parents);

        $middleware = $map[$name] ?? null;
        if ($middleware is null)
            throw new \InvalidArgumentException(
                'Unknown middleware alias ['.$name.'].',
            );
        return vec[$middleware];
    }

    protected static function parseMiddlewareGroup(
        string $name,
        dict<string, MiddlewareEntry> $map,
        dict<string, vec<RouteMiddleware>> $middlewareGroups,
        keyset<string> $parents,
    ): vec<MiddlewareEntry> {
        $group = $middlewareGroups[$name] ?? null;
        if ($group is null)
            throw new \InvalidArgumentException(
                'Unknown middleware group ['.$name.'].',
            );
        if (C\contains($parents, $name))
            throw new \LogicException(
                '['.$name.'] middleware group is referencing itself.',
            );

        $parents[] = $name;
        $resolved = vec[];
        foreach ($group as $entry) {
            foreach (
                self::resolveEntry($entry, $map, $middlewareGroups, $parents) as
                    $middleware
            )
                $resolved[] = $middleware;
        }
        return $resolved;
    }
}
