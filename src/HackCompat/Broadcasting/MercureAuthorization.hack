namespace HackCompat\Broadcasting;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Http\Cookie;

/**
 * Symfony Mercure's Authorization: the cookie that authorizes a browser
 * to subscribe to the hub. The cookie holds a subscriber JWT from the
 * hub's factory and is scoped to the hub's path, and to the domain the
 * application and the hub share when the hub is on another host.
 */
final class MercureAuthorization {
    public function __construct(
        private MercureHub $hub,
        // The cookie lifetime in seconds; 0 makes it a session cookie.
        private int $cookieLifetime = 0,
    ) {}

    // Create the authorization cookie with the grants and claims.
    public function createCookie(
        \Illuminate\Http\Request $request,
        vec<MercureGrant> $grants = vec[],
        dict<string, mixed> $additionalClaims = dict[],
    ): Cookie {
        $factory = $this->hub->getFactory();
        if ($factory is null)
            throw new \InvalidArgumentException(
                'The hub has no token factory to create a subscriber token.',
            );
        $url = $this->hub->getPublicUrl();
        $scheme = \parse_url($url, \PHP_URL_SCHEME);
        $name = $this->hub->getCookieName();
        if (
            $scheme === 'http' &&
            (
                Str\starts_with($name, '__Secure-') ||
                Str\starts_with($name, '__Host-')
            )
        )
            throw new \InvalidArgumentException(Str\format(
                'The "%s" cookie requires the hub "%s" to be served over HTTPS.',
                $name,
                $url,
            ));
        $path = \parse_url($url, \PHP_URL_PATH);
        $host = \parse_url($url, \PHP_URL_HOST);
        return new Cookie(
            $name,
            $factory->create($grants, $additionalClaims),
            $this->cookieLifetime > 0 ? \time() + $this->cookieLifetime : 0,
            $path is string && $path !== '' ? $path : '/',
            $host is string ? self::cookieDomain($request, $host) : null,
            $scheme !== 'http',
            true,
            false,
            Cookie::SAMESITE_STRICT,
        );
    }

    // The domain the cookie needs so the browser sends it to the hub.
    private static function cookieDomain(
        \Illuminate\Http\Request $request,
        string $hubHost,
    ): ?string {
        $cookieDomain = Str\lowercase($hubHost);
        $currentDomain = Str\lowercase($request->host());
        if ($cookieDomain === $currentDomain) return null;
        if (Str\ends_with($cookieDomain, '.'.$currentDomain))
            return $currentDomain;
        $hubParts = Vec\reverse(Str\split($cookieDomain, '.'));
        $appParts = Vec\reverse(Str\split($currentDomain, '.'));
        $common = vec[];
        foreach ($hubParts as $index => $part) {
            if (($appParts[$index] ?? null) !== $part) break;
            $common[] = $part;
        }
        if (C\count($common) < 2)
            throw new \RuntimeException(Str\format(
                'Unable to create authorization cookie for a hub on the different second-level domain "%s".',
                $cookieDomain,
            ));
        return '.'.Str\join(Vec\reverse($common), '.');
    }
}
