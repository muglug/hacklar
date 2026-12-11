namespace Illuminate\Routing;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type HackCompat\Http\RoutePath;

/**
 * Laravel's RouteUrlGenerator: the URL for a route, from its domain, URI
 * and parameters, with the generator's defaults and formatters. Route
 * parameters are strings keyed by name (Laravel also takes positional and
 * UrlRoutable values); parameters the route does not use become the query
 * string, sorted when the URL will be signed.
 */
final class RouteUrlGenerator {
    public function __construct(protected UrlGenerator $url) {}

    // Generate a URL for the given route.
    public function to(
        Route $route,
        dict<string, string> $parameters = dict[],
        bool $absolute = false,
        dict<string, string> $query = dict[],
        bool $signed = false,
    ): string {
        $names = keyset($route->parameterNames());
        $defaults = $this->url->getDefaultParameters();
        $routeParameters = dict[];
        foreach ($names as $key) {
            $binding = $route->bindingFieldFor($key);
            $defaultKey = $binding is null ? $key : $key.':'.$binding;
            $value = $parameters[$key] ?? '';
            if ($value === '')
                $value = $defaults[$defaultKey] ?? $defaults[$key] ?? '';
            if ($value !== '') $routeParameters[$key] = $value;
        }
        foreach ($parameters as $key => $value) {
            if (!C\contains($names, $key) && !C\contains_key($query, $key))
                $query[$key] = $value;
        }

        $root = $this->getRouteRoot($route, $routeParameters);
        $origin = $this->url->formattedRoot(
            $this->url->formatScheme().$root['authority'].$root['path'],
            $route,
        );
        $path = $this->url->formattedPath(
            self::replaceRouteParameters($route, $routeParameters),
            $route,
        );
        $url = $absolute ? $origin.$path : $path;
        $keys = Vec\keys($query);
        if ($signed) $keys = Vec\sort($keys);
        $pairs = vec[];
        foreach ($keys as $key) {
            invariant(
                !$signed || self::canonicalQueryName($key),
                'Invalid signed URL parameter',
            );
            $pairs[] = \rawurlencode($key).'='.\rawurlencode($query[$key]);
        }
        return C\is_empty($pairs) ? $url : $url.'?'.Str\join($pairs, '&');
    }

    // Laravel's getRouteDomain and addPortToDomain: the route's domain with
    // the root URL's port, or the root URL when the route has no domain.
    public function getRouteRoot(
        Route $route,
        dict<string, string> $parameters,
    ): UrlRoot {
        $root = $this->url->rootUrl();
        $domain = $route->resolveDomain($parameters);
        if ($domain is null) return $root;
        $port = Regex\first_match($root['authority'], re'/:[0-9]+$/D');
        $root['authority'] = $domain.($port[0] ?? '');
        $root['path'] = '';
        return $root;
    }

    // Laravel encodes the URI and then restores the characters in its
    // dontEncode list, so non-ASCII static segments are percent-encoded.
    private static function encodeStaticSegment(string $segment): string {
        return Str\replace_every(
            \rawurlencode($segment),
            dict[
                '%2F' => '/',
                '%40' => '@',
                '%3A' => ':',
                '%3B' => ';',
                '%2C' => ',',
                '%3D' => '=',
                '%2B' => '+',
                '%21' => '!',
                '%2A' => '*',
                '%7C' => '|',
                '%3F' => '?',
                '%26' => '&',
                '%23' => '#',
                '%25' => '%',
            ],
        );
    }

    // Replace the parameters on the route URI; a missing required
    // parameter is an error, and a catch-all parameter keeps its slashes.
    public static function replaceRouteParameters(
        Route $route,
        dict<string, string> $parameters,
    ): string {
        $segments = vec[];
        foreach (Str\split($route->uri(), '/') as $part) {
            if (!Str\starts_with($part, '{')) {
                $segments[] = self::encodeStaticSegment($part);
                continue;
            }
            $tail = RoutePath::catchAll($part);
            if ($tail is nonnull) {
                $components = Str\split($parameters[$tail] ?? '', '/');
                invariant(
                    C\every($components, RoutePath::validPathComponent<>),
                    'Missing or invalid URL parameter %s',
                    $tail,
                );
                $segments = Vec\concat(
                    $segments,
                    Vec\map($components, \rawurlencode<>),
                );
                continue;
            }
            $optional = Str\ends_with($part, '?}');
            $key = Str\slice($part, 1, Str\length($part) - ($optional ? 3 : 2));
            $value = $parameters[$key] ?? null;
            if ($value is null && $optional) continue;
            invariant(
                $value is nonnull &&
                    $value !== '' &&
                    $value !== '.' &&
                    $value !== '..',
                'Missing or invalid URL parameter %s',
                $key,
            );
            $segments[] = \rawurlencode($value);
        }
        // As Laravel's format(), the path always starts with one slash, so
        // routes registered without a leading slash generate the same URL.
        return '/'.Str\trim_left(Str\join($segments, '/'), '/');
    }

    private static function canonicalQueryName(string $name): bool {
        return Regex\matches($name, re'/^[A-Za-z_][A-Za-z_0-9-]*$/D');
    }
}
