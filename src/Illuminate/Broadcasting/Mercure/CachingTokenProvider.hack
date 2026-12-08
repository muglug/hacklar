namespace Illuminate\Broadcasting\Mercure;

use namespace HH\Lib\Str;
use type HackCompat\Broadcasting\MercureTokenProvider;

/**
 * Laravel's publisher token cache: reuses the wrapped provider's JWT until
 * $clockSkew seconds before it expires, so long-running workers do not
 * sign a token per update.
 */
final class CachingTokenProvider implements MercureTokenProvider {
    // The cached JWT.
    protected ?string $jwt = null;

    // The UNIX timestamp after which the cached JWT is refreshed.
    protected int $refreshAfter = 0;

    // Create a new caching token provider instance.
    public function __construct(
        protected MercureTokenProvider $provider,
        protected int $clockSkew = 30,
    ) {}

    // Get the JWT, minting a new one when the cached one nears expiry.
    public function getJwt(): string {
        $jwt = $this->jwt;
        if ($jwt is nonnull && \time() < $this->refreshAfter) return $jwt;
        $jwt = $this->provider->getJwt();
        $this->jwt = $jwt;
        $this->refreshAfter =
            ($this->expiresAt($jwt) ?? \PHP_INT_MAX) - $this->clockSkew;
        return $jwt;
    }

    // Get the "exp" claim of the given JWT, if any.
    protected function expiresAt(string $jwt): ?int {
        $payload = Str\split($jwt, '.')[1] ?? '';
        $decoded = \base64_decode((string)\strtr($payload, '-_', '+/'));
        $claims = self::decode(
            $decoded is string && $decoded !== '' ? $decoded : 'null',
        );
        if (!($claims is KeyedContainer<_, _>)) return null;
        $exp = $claims['exp'] ?? null;
        return $exp is null ? null : (int)$exp;
    }

    private static function decode(string $json): mixed {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
    }
}
