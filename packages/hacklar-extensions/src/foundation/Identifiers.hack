namespace Hacklar;

use namespace HH\Lib\{SecureRandom, Str};
abstract final class Identifiers {
    private static function millis(?int $timestamp): int {
        $value = $timestamp ?? (int)((float)\microtime(true) * 1000.0);
        invariant(
            $value >= 0 && $value <= 281474976710655,
            'Timestamp exceeds 48 bits',
        );
        return $value;
    }
    private static function uuid(string $hex, string $version): string {
        $variant = Str\slice('89ab', ((int)\hexdec($hex[16])) & 3, 1);
        return Str\slice($hex, 0, 8).
            '-'.
            Str\slice($hex, 8, 4).
            '-'.
            $version.
            Str\slice($hex, 13, 3).
            '-'.
            $variant.
            Str\slice($hex, 17, 3).
            '-'.
            Str\slice($hex, 20);
    }
    public static function uuid4(): string {
        return self::uuid(\bin2hex(SecureRandom\string(16)) as string, '4');
    }
    public static function uuid7(?int $timestamp = null): string {
        $prefix = Str\format('%012x', self::millis($timestamp));
        return self::uuid($prefix.\bin2hex(SecureRandom\string(10)), '7');
    }
    public static function ulid(?int $timestamp = null): string {
        $alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
        $time = self::millis($timestamp);
        $prefix = '';
        for ($i = 0; $i < 10; $i++) {
            $prefix = $alphabet[$time & 31].$prefix;
            $time >>= 5;
        }
        return $prefix.SecureRandom\string(16, $alphabet);
    }
}
