namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Str, Vec};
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
    ?'excluded_middleware' => vec<RouteMiddleware>,
    ?'scope_bindings' => bool,
    ?'missing' => MissingRouteModelHandler,
);

abstract final class RouteGroup {
    public static function merge(
        RouteGroupAttributes $new,
        RouteGroupAttributes $old,
        bool $prependExistingPrefix = true,
    ): RouteGroupAttributes {
        $merged = shape(
            'prefix' => self::formatPrefix($new, $old, $prependExistingPrefix),
            'as' => self::formatAs($new, $old),
            'middleware' => Vec\concat(
                $old['middleware'] ?? vec[],
                $new['middleware'] ?? vec[],
            ),
            'where' => self::formatWhere($new, $old),
            'metadata' => self::formatMetadata($new, $old),
        );
        $domain = $new['domain'] ?? $old['domain'] ?? null;
        if ($domain is nonnull) $merged['domain'] = $domain;
        $controller = $new['controller'] ?? $old['controller'] ?? null;
        if ($controller is nonnull) $merged['controller'] = $controller;
        $excluded = Vec\concat(
            $old['excluded_middleware'] ?? vec[],
            $new['excluded_middleware'] ?? vec[],
        );
        if (!C\is_empty($excluded)) $merged['excluded_middleware'] = $excluded;
        $scopeBindings =
            $new['scope_bindings'] ?? $old['scope_bindings'] ?? null;
        if ($scopeBindings is nonnull)
            $merged['scope_bindings'] = $scopeBindings;
        $missing = $new['missing'] ?? $old['missing'] ?? null;
        if ($missing is nonnull) $merged['missing'] = $missing;
        return $merged;
    }

    protected static function formatAs(
        RouteGroupAttributes $new,
        RouteGroupAttributes $old,
    ): string {
        return ($old['as'] ?? '').($new['as'] ?? '');
    }

    protected static function formatWhere(
        RouteGroupAttributes $new,
        RouteGroupAttributes $old,
    ): ResourceConstraints {
        return Dict\merge($old['where'] ?? dict[], $new['where'] ?? dict[]);
    }

    protected static function formatMetadata(
        RouteGroupAttributes $new,
        RouteGroupAttributes $old,
    ): RouteMetadata {
        return self::mergeMetadata(
            $old['metadata'] ?? dict[],
            $new['metadata'] ?? dict[],
        );
    }

    protected static function formatPrefix(
        RouteGroupAttributes $new,
        RouteGroupAttributes $old,
        bool $prependExistingPrefix = true,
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
                self::mergableMetadata($previous, $value)
            ) $value = self::mergeMetadata($previous, $value);
            $old[$key] = $value;
        }
        return $old;
    }

    // Two associative dicts merge key by key; anything else is replaced.
    protected static function mergableMetadata(mixed $old, mixed $new): bool {
        return $old is dict<_, _> &&
            $new is dict<_, _> &&
            self::isAssociative($old) &&
            self::isAssociative($new);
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
