namespace HackCompat\Http;

use namespace HH\Lib\{C, Regex, Str, Vec};

/**
 * Matches and renders route URIs segment by segment. Laravel compiles each
 * route to a regular expression with Symfony's RouteCompiler; here a URI is
 * a list of literal segments, {parameter} and {parameter?} segments and a
 * final {parameter...} catch-all, and where() constraints are callbacks
 * checked against the matched values.
 */
abstract final class RoutePath {
    public static function catchAll(string $part): ?string {
        return Str\starts_with($part, '{') && Str\ends_with($part, '...}')
            ? Str\slice($part, 1, Str\length($part) - 5)
            : null;
    }

    public static function validPathComponent(string $part): bool {
        return $part !== '' &&
            $part !== '.' &&
            $part !== '..' &&
            !Regex\matches($part, re'#[/\\\\\x00-\x1f\x7f]#');
    }

    public static function validate(string $path): void {
        $parts = Str\split($path, '/');
        $seenOptional = false;
        foreach ($parts as $i => $part) {
            $tail = self::catchAll($part);
            if ($tail is nonnull) {
                invariant(
                    $i === C\count($parts) - 1,
                    'Catch-all parameter must be last',
                );
                invariant(
                    Regex\matches($tail, re'/^[A-Za-z_][A-Za-z0-9_-]*$/D'),
                    'Invalid catch-all parameter name',
                );
            }
            // As in Laravel, optional parameters may only be followed by
            // other optional parameters.
            $optional = Str\ends_with($part, '?}');
            invariant(
                $optional || !$seenOptional,
                'Optional parameter must be last',
            );
            $seenOptional = $seenOptional || $optional;
        }
    }

    // The parameters of the path, or null when the pattern does not match.
    public static function match(
        string $pattern,
        string $path,
    ): ?dict<string, string> {
        // Laravel trims slashes from route URIs, so 'foo/{bar}' and
        // '/foo/{bar}' match the same paths, and matches the request path
        // without its trailing slash, so '/foo/' matches 'foo'.
        $trimmed = Str\trim_right($path, '/');
        $segments = Str\split(
            '/'.Str\trim_left($trimmed === '' ? '/' : $trimmed, '/'),
            '/',
        );
        // Laravel also trims the trailing slash of a route URI.
        $parts = Str\split(
            '/'.
            Str\trim_left(
                $pattern === '/' ? $pattern : Str\trim_right($pattern, '/'),
                '/',
            ),
            '/',
        );
        $values = dict[];
        foreach ($parts as $i => $part) {
            $tail = self::catchAll($part);
            if ($tail is nonnull) {
                $components = Vec\map(Vec\drop($segments, $i), \rawurldecode<>);
                if (
                    C\is_empty($components) ||
                    !C\every($components, self::validPathComponent<>)
                )
                    return null;
                $values[$tail] = Str\join($components, '/');
                return $values;
            }
            if (
                Str\starts_with($part, '{') &&
                Str\ends_with($part, '}') &&
                Str\search_last($part, '{') === 0
            ) {
                $optional = Str\ends_with($part, '?}');
                $segment = $segments[$i] ?? '';
                if ($segment === '') {
                    if ($optional) continue;
                    return null;
                }
                $values[Str\slice(
                    $part,
                    1,
                    Str\length($part) - ($optional ? 3 : 2),
                )] = \rawurldecode($segment);
            } else if (Str\contains($part, '{')) {
                // A segment mixing text and parameters, such as
                // "{id}.{ext}": each parameter matches lazily, as Symfony's
                // route compiler stops a parameter at the next separator.
                $matched = self::matchMixedSegment($part, $segments[$i] ?? '');
                if ($matched is null) return null;
                foreach ($matched as $name => $value)
                    $values[$name] = $value;
            } else if (
                ($segments[$i] ?? null) !== $part &&
                \rawurldecode($segments[$i] ?? '') !== $part
            ) return null;
        }
        return C\count($segments) > C\count($parts) ? null : $values;
    }

    private static function matchMixedSegment(
        string $part,
        string $segment,
    ): ?dict<string, string> {
        $names = vec[];
        $regex = '';
        $offset = 0;
        while (true) {
            $start = Str\search($part, '{', $offset);
            $end = $start is null ? null : Str\search($part, '}', $start);
            if ($start is null || $end is null) break;
            $regex .=
                \preg_quote(Str\slice($part, $offset, $start - $offset), '#');
            $name = Str\slice($part, $start + 1, $end - $start - 1);
            $optional = Str\ends_with($name, '?');
            $regex .= $optional ? '([^/]*?)' : '([^/]+?)';
            $names[] = Str\strip_suffix($name, '?');
            $offset = $end + 1;
        }
        $regex .= \preg_quote(Str\slice($part, $offset), '#');
        $found = null;
        if (
            \preg_match_with_matches(
                '#^'.$regex.'$#',
                $segment,
                inout $found,
            ) !==
                1
        )
            return null;
        $groups = Vec\map($found as KeyedContainer<_, _>, $g ==> (string)$g);
        $values = dict[];
        foreach ($names as $index => $name) {
            $value = $groups[$index + 1] ?? '';
            if ($value !== '') $values[$name] = \rawurldecode($value);
        }
        return $values;
    }

    // A fallback route matches its prefix with or without a remaining path.
    public static function matchFallback(
        string $pattern,
        string $path,
    ): ?dict<string, string> {
        $prefix = Str\strip_suffix($pattern, '/{fallbackPlaceholder...}');
        if ($prefix === '') {
            return dict[
                'fallbackPlaceholder' =>
                    \rawurldecode(Str\strip_prefix($path, '/')),
            ];
        }
        $parameters = self::match($prefix, Str\trim_right($path, '/'));
        if ($parameters is null) return self::match($pattern, $path);
        $parameters['fallbackPlaceholder'] = '';
        return $parameters;
    }
}
