namespace HackCompat\Broadcasting;

use namespace HH\Lib\{C, Str, Vec};

/**
 * Symfony Mercure's WebTokenFactory and DefaultClaimsTokenFactory: signs
 * JWTs with an HMAC secret (HS256, HS384 or HS512), adding the default
 * claims, iat and exp, and the grants as the authorization_details
 * claim. The RSA and ECDSA algorithms (and their passphrases) are not
 * supported.
 */
final class MercureTokenFactory {
    public function __construct(
        private string $secret,
        private string $algorithm = 'HS256',
        // The token lifetime in seconds; 0 uses Symfony's default hour.
        private int $lifetime = 3600,
        private dict<string, mixed> $defaultClaims = dict[],
    ) {
        if (!C\contains_key(self::hashes(), $algorithm))
            throw new \InvalidArgumentException(
                'Unsupported Mercure JWT algorithm "'.$algorithm.'".',
            );
    }

    // Create a JWT with the grants and the claims over the defaults.
    public function create(
        vec<MercureGrant> $grants = vec[],
        dict<string, mixed> $additionalClaims = dict[],
    ): string {
        $claims = $this->defaultClaims;
        foreach ($additionalClaims as $key => $value)
            $claims[$key] = $value;
        $now = \time();
        $claims['iat'] = $now;
        $claims['exp'] = $now + ($this->lifetime > 0 ? $this->lifetime : 3600);
        if (!C\is_empty($grants))
            $claims['authorization_details'] =
                Vec\map($grants, $grant ==> $grant->toDetail());
        $signing = self::encode(
            \json_encode(dict[
                'typ' => 'JWT',
                'alg' => $this->algorithm,
            ]) as string,
        ).
            '.'.
            self::encode(
                \json_encode($claims, \JSON_UNESCAPED_SLASHES) as string,
            );
        return $signing.
            '.'.
            self::encode(
                \hash_hmac(
                    self::hashes()[$this->algorithm],
                    $signing,
                    $this->secret,
                    true,
                ) as string,
            );
    }

    // Base64url without padding.
    public static function encode(string $data): string {
        return Str\trim_right(
            (string)\strtr(\base64_encode($data), '+/', '-_'),
            '=',
        );
    }

    private static function hashes(): dict<string, string> {
        return
            dict['HS256' => 'sha256', 'HS384' => 'sha384', 'HS512' => 'sha512'];
    }
}
