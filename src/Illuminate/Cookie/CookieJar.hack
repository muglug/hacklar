namespace Illuminate\Cookie;

use namespace HH\Lib\{C, Regex, Str};
abstract final class CookieJar {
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
}
