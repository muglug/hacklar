namespace Hacklar;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};

type HttpClientCookie = shape(
    'name' => string,
    'value' => string,
    'domain' => string,
    'path' => string,
    'host_only' => bool,
    'secure' => bool,
    'http_only' => bool,
    'same_site' => ?SameSite,
    'expires' => ?int,
    'max_age' => ?int,
);

type HttpClientCookieOrigin =
    shape('host' => string, 'path' => string, 'secure' => bool);

final class HttpClientCookieJar {
    private dict<string, HttpClientCookie> $cookies = dict[];

    public static function fromArray(
        dict<string, string> $cookies,
        string $domain,
    ): HttpClientCookieJar {
        $domain = self::normalizeDomain($domain);
        invariant(self::validDomain($domain), 'Invalid HTTP cookie domain');
        $jar = new self();
        foreach ($cookies as $name => $value) {
            invariant(self::validPair($name, $value), 'Invalid HTTP cookie');
            $cookie = shape(
                'name' => $name,
                'value' => $value,
                'domain' => $domain,
                'path' => '/',
                'host_only' => false,
                'secure' => false,
                'http_only' => false,
                'same_site' => null,
                'expires' => null,
                'max_age' => null,
            );
            $jar->cookies[self::key($cookie)] = $cookie;
        }
        return $jar;
    }

    public function toArray(): vec<HttpClientCookie> {
        $now = \time();
        return Vec\filter(
            $this->cookies,
            $cookie ==> !self::expired($cookie, $now),
        );
    }

    public function getCookieByName(string $name): ?HttpClientCookie {
        foreach ($this->toArray() as $cookie)
            if (Str\compare_ci($cookie['name'], $name) === 0) return $cookie;
        return null;
    }

    public function capture(string $url, vec<string> $lines): void {
        if (C\is_empty($lines)) return;
        $origin = self::origin($url);
        if ($origin is null) return;
        $now = \time();
        foreach ($lines as $line) {
            $cookie = self::parse($origin, $line, $now);
            if ($cookie is null) continue;
            $key = self::key($cookie);
            if (self::expired($cookie, $now)) unset($this->cookies[$key]);
            else $this->cookies[$key] = $cookie;
        }
    }

    public function headerFor(string $url): ?string {
        if (C\is_empty($this->cookies)) return null;
        $origin = self::origin($url);
        if ($origin is null) return null;
        $now = \time();
        $matches = vec[];
        foreach ($this->cookies as $key => $cookie) {
            if (self::expired($cookie, $now)) {
                unset($this->cookies[$key]);
                continue;
            }
            if (
                self::domainMatches(
                    $origin['host'],
                    $cookie['domain'],
                    $cookie['host_only'],
                ) &&
                self::pathMatches($origin['path'], $cookie['path']) &&
                (!$cookie['secure'] || $origin['secure'])
            ) $matches[] = $cookie;
        }
        if (C\is_empty($matches)) return null;
        $ordered =
            Vec\sort_by($matches, $cookie ==> -Str\length($cookie['path']));
        return Str\join(
            Vec\map($ordered, $cookie ==> $cookie['name'].'='.$cookie['value']),
            '; ',
        );
    }

    private static function parse(
        HttpClientCookieOrigin $origin,
        string $line,
        int $now,
    ): ?HttpClientCookie {
        $fields = Str\split($line, ';');
        $pair = Vec\map(Str\split($fields[0], '=', 2), Str\trim<>);
        $name = $pair[0];
        $value = $pair[1] ?? null;
        if ($value is null || !self::validPair($name, $value)) return null;

        $attributes = dict[];
        foreach (Vec\drop($fields, 1) as $field) {
            $parts = Vec\map(Str\split($field, '=', 2), Str\trim<>);
            $attributes[Str\lowercase($parts[0])] = $parts[1] ?? '';
        }
        $domainAttribute = $attributes['domain'] ?? '';
        $hostOnly = $domainAttribute === '';
        $host = $origin['host'];
        $domain = $hostOnly ? $host : self::normalizeDomain($domainAttribute);
        if (
            !self::validDomain($domain) ||
            !self::domainMatches($host, $domain, false)
        )
            return null;

        $path = $attributes['path'] ?? '';
        if (
            !Str\starts_with($path, '/') ||
            Regex\matches($path, re'/[\x00-\x1f\x7f]/')
        ) {
            $lastSlash = Str\search_last($origin['path'], '/');
            $path = $lastSlash is null || $lastSlash === 0
                ? '/'
                : Str\slice($origin['path'], 0, $lastSlash);
        }

        $age = $attributes['max-age'] ?? '';
        $maxAge = Regex\matches($age, re'/^-?[0-9]+$/D') ? (int)$age : null;
        $date = $attributes['expires'] ?? '';
        $expires = $date === '' ? null : \strtotime($date, $now);
        if ($maxAge is nonnull) {
            $expires = $maxAge <= 0
                ? $now
                : $now + Math\minva($maxAge, \PHP_INT_MAX - $now);
        }

        return shape(
            'name' => $name,
            'value' => $value,
            'domain' => $domain,
            'path' => $path,
            'host_only' => $hostOnly,
            'secure' => C\contains_key($attributes, 'secure'),
            'http_only' => C\contains_key($attributes, 'httponly'),
            'same_site' => SameSite::coerce(
                Str\capitalize(Str\lowercase($attributes['samesite'] ?? '')),
            ),
            'expires' => $expires is int ? $expires : null,
            'max_age' => $maxAge,
        );
    }

    private static function key(HttpClientCookie $cookie): string {
        return $cookie['domain']."\0".$cookie['path']."\0".$cookie['name'];
    }

    private static function expired(HttpClientCookie $cookie, int $now): bool {
        $expires = $cookie['expires'];
        return $expires is nonnull && $expires <= $now;
    }

    private static function validPair(string $name, string $value): bool {
        return
            Regex\matches($name, re'/^[A-Za-z0-9!#$%&\x27*+.^_\x60|~-]+$/D') &&
            Regex\matches(
                $value,
                re'/^(?:[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]*|"[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]*")$/D',
            );
    }

    private static function normalizeDomain(string $domain): string {
        return Str\lowercase(Str\strip_prefix($domain, '.'));
    }

    private static function validDomain(string $domain): bool {
        return Regex\matches(
            $domain,
            re'/^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)*|\[[a-f0-9:.]+\])$/D',
        );
    }

    private static function domainMatches(
        string $host,
        string $domain,
        bool $hostOnly,
    ): bool {
        return $host === $domain ||
            (
                !$hostOnly &&
                !Regex\matches($host, re'/^(?:[0-9]+\.){3}[0-9]+$/D') &&
                Str\ends_with($host, '.'.$domain)
            );
    }

    private static function pathMatches(string $path, string $scope): bool {
        if ($path === $scope) return true;
        $prefix = Str\ends_with($scope, '/') ? $scope : $scope.'/';
        return Str\starts_with($path, $prefix);
    }

    private static function origin(string $url): ?HttpClientCookieOrigin {
        $uri = self::urlParts($url);
        if ($uri is null) return null;
        $host = $uri['host'] ?? null;
        $path = $uri['path'] ?? null;
        $scheme = Str\lowercase(($uri['scheme'] ?? '') as string);
        if (!($host is string) || ($scheme !== 'http' && $scheme !== 'https'))
            return null;
        return shape(
            'host' => Str\lowercase(Str\strip_suffix($host, '.')),
            'path' => self::normalizePath($path is string ? $path : '/'),
            'secure' => $scheme === 'https',
        );
    }

    private static function urlParts(string $url): ?dict<arraykey, mixed> {
        $uri = \parse_url($url);
        return $uri is dict<_, _> ? $uri : null;
    }

    private static function normalizePath(string $path): string {
        if ($path === '') return '/';
        $segments = vec[];
        $parts = Str\split($path, '/');
        $last = C\count($parts) - 1;
        foreach ($parts as $index => $part) {
            if ($part === '.' || $part === '..') {
                if ($part === '..' && C\count($segments) > 1)
                    $segments = Vec\take($segments, C\count($segments) - 1);
                if ($index === $last) $segments[] = '';
            } else $segments[] = $part;
        }
        return Str\join($segments, '/');
    }
}
