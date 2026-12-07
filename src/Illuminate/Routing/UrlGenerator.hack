namespace Illuminate\Routing;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Http\Request;
final class UrlGenerator {
    private string $authority;
    private vec<string> $keys;
    public function __construct(
        private string $origin,
        string $key,
        vec<string> $previous = vec[],
        private ?\Hacklar\Clock $clock = null,
    ) {
        $parts = Str\split($origin, '://', 2);
        invariant(
            C\count($parts) === 2 &&
                ($parts[0] === 'http' || $parts[0] === 'https') &&
                Regex\matches(
                    $parts[1],
                    re'/^(?:[A-Za-z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]+)?$/D',
                ),
            'Expected absolute application origin',
        );
        $this->authority = Str\lowercase($parts[1]);
        $this->keys = Vec\concat(vec[$key], $previous);
        foreach ($this->keys as $secret)
            invariant($secret !== '', 'A signing key is required');
    }
    private function mac(string $url, string $key): string {
        return \hash_hmac('sha256', $url, $key) as string;
    }

    private function originFor(
        Route $route,
        dict<string, string> $parameters,
    ): string {
        $domain = $route->resolveDomain($parameters);
        if ($domain is null) return $this->origin;
        $scheme = Str\split($this->origin, '://', 2)[0];
        $port = Regex\first_match($this->authority, re'/:[0-9]+$/D');
        return $scheme.'://'.$domain.($port[0] ?? '');
    }

    public static function previous(
        Request $request,
        ?string $fallback = null,
    ): string {
        return self::localTarget($request, $request->header('referer')) ??
            self::localTarget($request, $request->session?->previousUrl()) ??
            self::localTarget($request, $fallback) ??
            '/';
    }

    public static function localTarget(
        Request $request,
        ?string $target,
    ): ?string {
        if (
            $target is null || Regex\matches($target, re'/[\x00-\x20\x7f\\\\]/')
        ) return null;
        if (!Str\starts_with($target, '/')) {
            $target = self::sameOriginPath($request, $target);
            if ($target is null) return null;
        }

        $path =
            \rawurldecode(Str\split(Str\split($target, '?', 2)[0], '#', 2)[0]);
        return Str\starts_with($path, '/') &&
            !Str\starts_with($path, '//') &&
            !Regex\matches($path, re'/[\x00-\x20\x7f\\\\]/')
            ? $target
            : null;
    }

    private static function sameOriginPath(
        Request $request,
        string $target,
    ): ?string {
        $parts = self::urlParts($target);
        $origin = self::urlParts($request->schemeAndHttpHost());
        if ($parts is null || $origin is null) return null;

        $scheme = $parts['scheme'] ?? null;
        $host = $parts['host'] ?? null;
        $originScheme = $origin['scheme'] ?? null;
        if (
            !($scheme is string) ||
            !($host is string) ||
            Str\lowercase($scheme) !== $originScheme ||
            Str\lowercase($host) !== ($origin['host'] ?? null) ||
            C\contains_key($parts, 'user') ||
            C\contains_key($parts, 'pass')
        ) return null;

        $defaultPort = $originScheme === 'https' ? 443 : 80;
        if (
            ($parts['port'] ?? $defaultPort) !==
                ($origin['port'] ?? $defaultPort)
        ) return null;
        $path = ($parts['path'] ?? '/') as string;
        $query = $parts['query'] ?? null;
        $fragment = $parts['fragment'] ?? null;
        if ($query is string) $path .= '?'.$query;
        if ($fragment is string) $path .= '#'.$fragment;
        return $path;
    }

    private static function urlParts(string $url): ?dict<arraykey, mixed> {
        $parsed = \parse_url($url);
        return $parsed is dict<_, _> ? $parsed : null;
    }

    public function route(
        \Illuminate\Routing\Router $router,
        string $name,
        dict<string, string> $parameters,
        dict<string, string> $query = dict[],
        ?int $expires = null,
    ): string {
        foreach ($query as $key => $_) {
            invariant(
                Regex\matches($key, re'/^[A-Za-z_][A-Za-z_0-9-]*$/D') &&
                    $key !== 'expires' &&
                    $key !== 'signature',
                'Invalid signed URL parameter',
            );
        }
        if ($expires is nonnull) $query['expires'] = (string)$expires;
        $pairs = vec[];
        foreach (Vec\sort(Vec\keys($query)) as $key)
            $pairs[] = $key.'='.\rawurlencode($query[$key]);
        $origin = $this->originFor($router->getRouteByName($name), $parameters);
        $url = $origin.$router->url($name, $parameters);
        if (!C\is_empty($pairs)) $url .= '?'.Str\join($pairs, '&');
        return $url.
            (C\is_empty($pairs) ? '?' : '&').
            'signature='.
            $this->mac($url, $this->keys[0]);
    }
    public function verify(
        \Illuminate\Http\Request $request,
        keyset<string> $ignore = keyset[],
    ): void {
        $invalid = new \Hacklar\HttpError(403, 'Invalid signature');
        $route = $request->route();
        $origin = $route is nonnull && $route->getDomain() is nonnull
            ? $this->originFor($route, $route->originalParameters())
            : $this->origin;
        if (
            Str\lowercase($request->header('host') ?? '') !==
                Str\lowercase(Str\split($origin, '://', 2)[1]) ||
            !Str\starts_with($origin, $request->scheme.'://')
        ) throw $invalid;
        $kept = vec[];
        $signature = null;
        $expiry = null;
        foreach (Str\split($request->rawQuery, '&') as $pair) {
            $parts = Str\split($pair, '=', 2);
            $key = $parts[0];
            $value = $parts[1] ?? '';
            if ($key === 'signature') {
                if (
                    $signature is nonnull ||
                    !Regex\matches($value, re'/^[a-f0-9]{64}$/D')
                ) throw $invalid;
                $signature = $value;
            } else {
                if ($key === 'expires') {
                    if ($expiry is nonnull || (string)(int)$value !== $value)
                        throw $invalid;
                    $expiry = (int)$value;
                } else if (C\contains($ignore, $key)) {
                    // Only canonical scalar names may be ignored. PHP normalizes other
                    // spellings (such as dotted names) when populating request parameters.
                    if (!Regex\matches($key, re'/^[A-Za-z_][A-Za-z_0-9-]*$/D'))
                        throw $invalid;
                    continue;
                }
                $kept[] = $pair;
            }
        }
        if ($signature is null) throw $invalid;
        $url = $origin.$request->path;
        if (!C\is_empty($kept)) $url .= '?'.Str\join($kept, '&');
        $valid = false;
        foreach ($this->keys as $key)
            if (\hash_equals($this->mac($url, $key), $signature)) $valid = true;
        if (!$valid) throw $invalid;
        if (
            $expiry is nonnull &&
            $expiry < ($this->clock?->timestamp() ?? \time())
        )
            throw new \Hacklar\HttpError(403, 'This link has expired');
    }
}
