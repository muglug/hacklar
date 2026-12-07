namespace Illuminate\Cookie;

use namespace HH\Lib\{C, Regex, Str, Vec};

/**
 * The static helpers build Set-Cookie lines directly. An instance holds
 * default scope and the cookies queued for AddQueuedCookiesToResponse.
 */
final class CookieJar {
    use \Illuminate\Support\InteractsWithTime;

    private string $path = '/';
    private ?string $domain = null;
    private ?bool $secure = null;
    private ?\Hacklar\SameSite $sameSite = \Hacklar\SameSite::LAX;
    // Set-Cookie lines by cookie name, then path.
    private dict<string, dict<string, string>> $queued = dict[];

    public static function set(
        \Illuminate\Http\Response $response,
        string $name,
        string $value,
        \Hacklar\CookieOptions $options = shape(),
    ): void {
        $response->cookie(self::make($name, $value, $options));
    }

    public static function make(
        string $name,
        string $value,
        \Hacklar\CookieOptions $options = shape(),
    ): string {
        $secure = $options['secure'] ?? true;
        $partitioned = $options['partitioned'] ?? false;
        $site = Shapes::keyExists($options, 'same_site')
            ? $options['same_site']
            : \Hacklar\SameSite::LAX;
        $path = $options['path'] ?? '/';
        $domain = Str\lowercase($options['domain'] ?? '');
        invariant(
            Regex\matches($name, re'/^[A-Za-z0-9!#$%&\x27*+.^_\x60|~-]+$/D'),
            'Invalid cookie name',
        );
        invariant(
            Regex\matches($path, re'~^/[\x20-\x3a\x3c-\x7e]*$~D') &&
                (
                    $domain === '' ||
                    Regex\matches($domain, re'/^\.?[a-z0-9.-]+$/D')
                ),
            'Invalid cookie scope',
        );
        invariant(
            $secure ||
                (
                    $site !== \Hacklar\SameSite::NONE &&
                    !$partitioned &&
                    !Str\starts_with($name, '__Host-') &&
                    !Str\starts_with($name, '__Secure-')
                ),
            'Cookie requires HTTPS',
        );
        invariant(
            !Str\starts_with($name, '__Host-') ||
                ($domain === '' && $path === '/'),
            'Invalid host cookie scope',
        );
        $line = $name.'='.\rawurlencode($value).'; Path='.$path;
        if ($domain !== '') $line .= '; Domain='.$domain;
        if ($secure) $line .= '; Secure';
        if ($options['http_only'] ?? true) $line .= '; HttpOnly';
        if ($site is nonnull) $line .= '; SameSite='.$site;
        $age = $options['max_age'] ?? null;
        if ($age is nonnull)
            $line .= '; Max-Age='.(string)$age;
        $expires = $options['expires'] ?? null;
        if ($expires is nonnull)
            $line .= '; Expires='.\gmdate('D, d M Y H:i:s', $expires).' GMT';
        if ($partitioned) $line .= '; Partitioned';
        return $line;
    }
    public static function forget(
        \Illuminate\Http\Response $response,
        string $name,
        \Hacklar\CookieOptions $options = shape(),
    ): void {
        $options['max_age'] = 0;
        $options['expires'] = 1;
        self::set($response, $name, '', $options);
    }

    // Five years, as Laravel's forever cookies last.
    public static function forever(
        string $name,
        string $value,
        \Hacklar\CookieOptions $options = shape(),
    ): string {
        $options['max_age'] = 576000 * 60;
        return self::make($name, $value, $options);
    }

    public function hasQueued(string $key, ?string $path = null): bool {
        return $this->queued($key, null, $path) is nonnull;
    }

    public function queued(
        string $key,
        ?string $default = null,
        ?string $path = null,
    ): ?string {
        $queued = $this->queued[$key] ?? null;
        if ($queued is null) return $default;
        if ($path is null) return C\last($queued) ?? $default;
        return $queued[$path] ?? $default;
    }

    public function queue(
        string $name,
        string $value,
        \Hacklar\CookieOptions $options = shape(),
    ): void {
        $options = $this->getPathAndDomain($options);
        $this->queued[$name] ??= dict[];
        $this->queued[$name][$options['path'] ?? '/'] =
            self::make($name, $value, $options);
    }

    public function expire(
        string $name,
        ?string $path = null,
        ?string $domain = null,
    ): void {
        $options = shape();
        if ($path is nonnull) $options['path'] = $path;
        if ($domain is nonnull) $options['domain'] = $domain;
        $options['max_age'] = 0;
        $options['expires'] = 1;
        $this->queue($name, '', $options);
    }

    public function unqueue(string $name, ?string $path = null): void {
        if ($path is null) {
            unset($this->queued[$name]);
            return;
        }
        if (!C\contains_key($this->queued, $name)) return;
        unset($this->queued[$name][$path]);
        if (C\is_empty($this->queued[$name])) unset($this->queued[$name]);
    }

    // Fills the scope the options leave out from the jar's defaults.
    protected function getPathAndDomain(
        \Hacklar\CookieOptions $options,
    ): \Hacklar\CookieOptions {
        $path = $options['path'] ?? '';
        $options['path'] = $path === '' ? $this->path : $path;
        $domain = $options['domain'] ?? '';
        if ($domain === '' && $this->domain is nonnull)
            $options['domain'] = $this->domain;
        if (!Shapes::keyExists($options, 'secure') && $this->secure is nonnull)
            $options['secure'] = $this->secure;
        if (
            ($options['same_site'] ?? null) is null &&
            $this->sameSite is nonnull
        )
            $options['same_site'] = $this->sameSite;
        return $options;
    }

    public function setDefaultPathAndDomain(
        string $path,
        ?string $domain,
        bool $secure = false,
        ?\Hacklar\SameSite $sameSite = null,
    ): this {
        $this->path = $path;
        $this->domain = $domain;
        $this->secure = $secure;
        $this->sameSite = $sameSite;
        return $this;
    }

    public function getQueuedCookies(): vec<string> {
        return Vec\flatten(Vec\map($this->queued, $paths ==> vec($paths)));
    }

    public function flushQueuedCookies(): this {
        $this->queued = dict[];
        return $this;
    }
}
