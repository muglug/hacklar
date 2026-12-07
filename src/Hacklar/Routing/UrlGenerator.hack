namespace Hacklar\Routing;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type Hacklar\Http\Request;
use type Hacklar\Routing\Exceptions\InvalidSignatureException;

case type SignedUrlExpiration = int
    | \DateTime
    | \DateTimeImmutable
    | \DateInterval;
case type SignatureQueryIgnore = keyset<string> | (function(string): bool);

final class UrlGenerator {
    private string $authority;
    private vec<string> $keys;
    private dict<string, string> $defaultParameters = dict[];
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
        Router $router,
        string $name,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        return $this->namedUrl(
            $router,
            $name,
            $parameters,
            $absolute,
            dict[],
            false,
        );
    }

    public function defaults(dict<string, string> $defaults): void {
        $this->defaultParameters =
            Dict\merge($this->defaultParameters, $defaults);
    }

    public function getDefaultParameters(): dict<string, string> {
        return $this->defaultParameters;
    }

    public function signedRoute(
        Router $router,
        string $name,
        dict<string, string> $parameters = dict[],
        ?SignedUrlExpiration $expiration = null,
        bool $absolute = true,
        dict<string, string> $query = dict[],
    ): string {
        foreach (Vec\keys(Dict\merge($parameters, $query)) as $key) {
            invariant(
                $key !== 'expires' && $key !== 'signature',
                'Signed URL parameter %s is reserved',
                $key,
            );
        }
        if ($expiration is nonnull && $expiration !== 0)
            $query['expires'] = (string)$this->availableAt($expiration);
        $url = $this->namedUrl(
            $router,
            $name,
            $parameters,
            $absolute,
            $query,
            true,
        );
        return $url.
            (Str\contains($url, '?') ? '&' : '?').
            'signature='.
            $this->mac($url, $this->keys[0]);
    }

    public function temporarySignedRoute(
        Router $router,
        string $name,
        SignedUrlExpiration $expiration,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        return $this->signedRoute(
            $router,
            $name,
            $parameters,
            $expiration,
            $absolute,
        );
    }

    private function namedUrl(
        Router $router,
        string $name,
        dict<string, string> $parameters,
        bool $absolute,
        dict<string, string> $query,
        bool $signed,
    ): string {
        $route = $router->getRouteByName($name);
        $names = keyset($route->parameterNames());
        $routeParameters = dict[];
        foreach ($names as $key) {
            $binding = $route->bindingFieldFor($key);
            $defaultKey = $binding is null ? $key : $key.':'.$binding;
            $value = $parameters[$key] ?? '';
            if ($value === '')
                $value = $this->defaultParameters[$defaultKey] ??
                    $this->defaultParameters[$key] ??
                    '';
            if ($value !== '') $routeParameters[$key] = $value;
        }
        foreach ($parameters as $key => $value) {
            if (!C\contains($names, $key) && !C\contains_key($query, $key))
                $query[$key] = $value;
        }

        $origin = $this->originFor($route, $routeParameters);
        $url = ($absolute ? $origin : '').$router->url($name, $routeParameters);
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

    private function availableAt(SignedUrlExpiration $expiration): int {
        if ($expiration is int) {
            $now = $this->now();
            invariant(
                ($expiration <= 0 || $now <= \PHP_INT_MAX - $expiration) &&
                    ($expiration >= 0 || $now >= \PHP_INT_MIN - $expiration),
                'Signed URL expiration is out of range',
            );
            return $now + $expiration;
        }
        if ($expiration is \DateInterval) {
            $now = $this->clock?->now() ?? new \DateTimeImmutable();
            return $now->add($expiration)->getTimestamp();
        }
        return $expiration->getTimestamp();
    }

    private function now(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public function hasValidSignature(
        Request $request,
        bool $absolute = true,
        SignatureQueryIgnore $ignoreQuery = keyset[],
    ): bool {
        return $this->hasCorrectSignature($request, $absolute, $ignoreQuery) &&
            $this->signatureHasNotExpired($request);
    }

    public function hasValidRelativeSignature(
        Request $request,
        SignatureQueryIgnore $ignoreQuery = keyset[],
    ): bool {
        return $this->hasValidSignature($request, false, $ignoreQuery);
    }

    public function verify(
        Request $request,
        SignatureQueryIgnore $ignore = keyset[],
        bool $absolute = true,
    ): void {
        if (!$this->hasCorrectSignature($request, $absolute, $ignore))
            throw new InvalidSignatureException();
        list($valid, $expires) = self::expiresAt($request);
        if (!$valid) throw new InvalidSignatureException();
        if ($expires is nonnull && $expires < $this->now())
            throw new InvalidSignatureException('This link has expired');
    }

    public function hasCorrectSignature(
        Request $request,
        bool $absolute = true,
        SignatureQueryIgnore $ignoreQuery = keyset[],
    ): bool {
        $origin = $absolute ? $this->requestOrigin($request) : '';
        if ($origin is null) return false;
        $kept = vec[];
        $signature = null;
        foreach (Str\split($request->rawQuery, '&') as $pair) {
            $parts = Str\split($pair, '=', 2);
            $key = $parts[0];
            if ($key === 'signature') {
                $value = $parts[1] ?? '';
                if (
                    $signature is nonnull ||
                    !Regex\matches($value, re'/^[a-f0-9]{64}$/D')
                )
                    return false;
                $signature = $value;
                continue;
            }
            if ($key !== 'expires' && self::ignores($ignoreQuery, $key)) {
                // Noncanonical names can be normalized to different request parameters.
                if (!self::canonicalQueryName($key)) return false;
                continue;
            }
            $kept[] = $pair;
        }
        if ($signature is null) return false;
        $url = $origin.$request->path;
        if (!C\is_empty($kept)) $url .= '?'.Str\join($kept, '&');
        foreach ($this->keys as $key)
            if (\hash_equals($this->mac($url, $key), $signature)) return true;
        return false;
    }

    private function requestOrigin(Request $request): ?string {
        $route = $request->route();
        $origin = $route is nonnull && $route->getDomain() is nonnull
            ? $this->originFor($route, $route->originalParameters())
            : $this->origin;
        if (
            Str\lowercase($request->header('host') ?? '') !==
                Str\lowercase(Str\split($origin, '://', 2)[1]) ||
            !Str\starts_with($origin, $request->scheme.'://')
        ) return null;
        return $origin;
    }

    public function signatureHasNotExpired(Request $request): bool {
        list($valid, $expires) = self::expiresAt($request);
        return $valid && ($expires is null || $expires >= $this->now());
    }

    private static function expiresAt(Request $request): (bool, ?int) {
        $expires = null;
        foreach (Str\split($request->rawQuery, '&') as $pair) {
            $parts = Str\split($pair, '=', 2);
            if ($parts[0] !== 'expires') continue;
            $value = $parts[1] ?? '';
            if ($expires is nonnull || (string)(int)$value !== $value)
                return tuple(false, null);
            $expires = (int)$value;
        }
        return tuple(true, $expires);
    }

    private static function ignores(
        SignatureQueryIgnore $ignore,
        string $key,
    ): bool {
        return $ignore is keyset<_> ? C\contains($ignore, $key) : $ignore($key);
    }

    private static function canonicalQueryName(string $name): bool {
        return Regex\matches($name, re'/^[A-Za-z_][A-Za-z_0-9-]*$/D');
    }
}
