namespace Illuminate\Foundation\Http;

use type Illuminate\Cookie\CookieJar;
use type Hacklar\CookieOptions;

abstract final class MaintenanceModeBypassCookie {
    const string NAME = 'laravel_maintenance';
    const int LIFETIME = 43200;

    public static function create(
        string $key,
        CookieOptions $options = shape(),
        ?int $now = null,
    ): string {
        $expires = ($now ?? \time()) + self::LIFETIME;
        $payload = shape(
            'expires_at' => $expires,
            'mac' => self::mac((string)$expires, $key),
        );
        $options['expires'] = $expires;
        $options['max_age'] = self::LIFETIME;
        return CookieJar::make(
            self::NAME,
            \base64_encode(\json_encode($payload) as string),
            $options,
        );
    }

    public static function isValid(
        string $cookie,
        string $key,
        ?int $now = null,
    ): bool {
        $json = \base64_decode($cookie, true);
        if (!($json is string)) return false;
        return self::validPayload(
            \json_decode($json, true, 4, \JSON_FB_HACK_ARRAYS),
            $key,
            $now ?? \time(),
        );
    }

    private static function validPayload(
        mixed $payload,
        string $key,
        int $now,
    ): bool {
        if (!($payload is dict<_, _>)) return false;
        $expires = $payload['expires_at'] ?? null;
        $mac = $payload['mac'] ?? null;
        return (
            $expires is int || ($expires is string && \is_numeric($expires))
        ) &&
            $mac is string &&
            (int)$expires >= $now &&
            \hash_equals(self::mac((string)$expires, $key), $mac);
    }

    private static function mac(string $expires, string $key): string {
        return \hash_hmac('sha256', $expires, $key) as string;
    }
}
