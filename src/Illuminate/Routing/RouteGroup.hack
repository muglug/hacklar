namespace Illuminate\Routing;

use namespace HH\Lib\{Dict, Str, Vec};
use type Hacklar\ControllerActions;

type RouteMetadata = dict<arraykey, mixed>;
type RouteGroupAttributes = shape(
    ?'prefix' => string,
    ?'as' => string,
    ?'middleware' => vec<RouteMiddleware>,
    ?'controller' => ControllerActions,
    ?'domain' => string,
    ?'where' => ResourceConstraints,
    ?'metadata' => RouteMetadata,
);

abstract final class RouteGroup {
    public static function merge(
        RouteGroupAttributes $new,
        RouteGroupAttributes $old,
        bool $prependExistingPrefix = true,
    ): RouteGroupAttributes {
        $merged = shape(
            'prefix' => self::formatPrefix($new, $old, $prependExistingPrefix),
            'as' => ($old['as'] ?? '').($new['as'] ?? ''),
            'middleware' => Vec\concat(
                $old['middleware'] ?? vec[],
                $new['middleware'] ?? vec[],
            ),
            'where' =>
                Dict\merge($old['where'] ?? dict[], $new['where'] ?? dict[]),
            'metadata' => self::mergeMetadata(
                $old['metadata'] ?? dict[],
                $new['metadata'] ?? dict[],
            ),
        );
        $domain = $new['domain'] ?? $old['domain'] ?? null;
        if ($domain is nonnull) $merged['domain'] = $domain;
        $controller = $new['controller'] ?? $old['controller'] ?? null;
        if ($controller is nonnull) $merged['controller'] = $controller;
        return $merged;
    }

    private static function formatPrefix(
        RouteGroupAttributes $new,
        RouteGroupAttributes $old,
        bool $prependExistingPrefix,
    ): string {
        $outer = Str\trim($old['prefix'] ?? '', '/');
        $inner = Str\trim($new['prefix'] ?? '', '/');
        list($first, $second) = $prependExistingPrefix
            ? tuple($outer, $inner)
            : tuple($inner, $outer);
        $prefix = Str\trim($first.'/'.$second, '/');
        return $prefix === '' ? '' : '/'.$prefix;
    }

    public static function mergeMetadata(
        RouteMetadata $old,
        RouteMetadata $new,
    ): RouteMetadata {
        foreach ($new as $key => $value) {
            $previous = $old[$key] ?? null;
            if (
                $previous is dict<_, _> &&
                $value is dict<_, _> &&
                self::isAssociative($previous) &&
                self::isAssociative($value)
            ) {
                $value = self::mergeMetadata($previous, $value);
            }
            $old[$key] = $value;
        }
        return $old;
    }

    private static function isAssociative(RouteMetadata $metadata): bool {
        $index = 0;
        foreach ($metadata as $key => $_) {
            if ($key !== $index) return true;
            $index++;
        }
        return false;
    }
}
