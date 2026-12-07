namespace Illuminate\Cookie;

use namespace HH\Lib\Str;

abstract final class CookieValuePrefix {
    public static function create(string $cookieName, string $key): string {
        return (\hash_hmac('sha1', $cookieName.'v2', $key) as string).'|';
    }

    public static function remove(string $cookieValue): string {
        return
            Str\length($cookieValue) <= 41 ? '' : Str\slice($cookieValue, 41);
    }

    public static function validate(
        string $cookieName,
        string $cookieValue,
        vec<string> $keys,
    ): ?string {
        foreach ($keys as $key) {
            if (Str\starts_with($cookieValue, self::create($cookieName, $key)))
                return self::remove($cookieValue);
        }
        return null;
    }
}
