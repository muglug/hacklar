namespace Illuminate\Database\Eloquent\Casts;

use namespace HH\Lib\{C, Str};
use type HackCompat\Database\ValueCast;
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;

/**
 * Laravel's AsBinary: a 16-byte binary column read as a UUID or ULID
 * string. Laravel encodes through BinaryCodec, whose format registry needs
 * the default context; the pure set() here converts the two built-in
 * formats directly. uuid(), ulid() and of() return the caster, where
 * Laravel returns a cast string.
 */
final abstract class AsBinary {
    const string CROCKFORD = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

    public static function castUsing(
        vec<string> $arguments,
    ): CastsAttributes<?string, string> {
        $format = $arguments[0] ?? null;
        if ($format is null)
            throw new \InvalidArgumentException(
                'The binary codec format is required.',
            );
        if (!C\contains(vec['uuid', 'ulid'], $format))
            throw new \InvalidArgumentException(Str\format(
                'Unsupported binary codec format [%s]. Allowed formats are: %s.',
                $format,
                'uuid, ulid',
            ));
        $uuid = $format === 'uuid';
        return new ValueCast(
            (?string $value) ==> {
                if ($value is null || $value === '') return '';
                return $uuid
                    ? self::uuidFromBinary($value)
                    : self::ulidFromBinary($value);
            },
            (string $value)[] ==> {
                if ($value === '') return null;
                return $uuid
                    ? self::uuidToBinary($value)
                    : self::ulidToBinary($value);
            },
        );
    }

    public static function uuid(): CastsAttributes<?string, string> {
        return self::castUsing(vec['uuid']);
    }

    public static function ulid(): CastsAttributes<?string, string> {
        return self::castUsing(vec['ulid']);
    }

    public static function of(
        string $format,
    ): CastsAttributes<?string, string> {
        return self::castUsing(vec[$format]);
    }

    private static function uuidFromBinary(string $binary)[]: string {
        if (Str\length($binary) !== 16) return $binary;
        $hex = (string)\bin2hex($binary);
        return Str\slice($hex, 0, 8).
            '-'.
            Str\slice($hex, 8, 4).
            '-'.
            Str\slice($hex, 12, 4).
            '-'.
            Str\slice($hex, 16, 4).
            '-'.
            Str\slice($hex, 20);
    }

    private static function uuidToBinary(string $uuid)[]: string {
        $hex = Str\replace($uuid, '-', '');
        if (Str\length($hex) !== 32) return $uuid;
        return (string)\hex2bin($hex);
    }

    // The 128 bits as 26 Crockford base-32 digits, the first carrying two.
    private static function ulidFromBinary(string $binary)[]: string {
        if (Str\length($binary) !== 16) return $binary;
        $bits = '00';
        for ($i = 0; $i < 16; $i++)
            $bits .= Str\pad_left(\decbin(\ord($binary[$i])), 8, '0');
        $ulid = '';
        for ($i = 0; $i < 26; $i++)
            $ulid .=
                self::CROCKFORD[\bindec(Str\slice($bits, $i * 5, 5)) as int];
        return $ulid;
    }

    private static function ulidToBinary(string $ulid)[]: string {
        if (Str\length($ulid) !== 26) return $ulid;
        $upper = Str\uppercase($ulid);
        $bits = '';
        for ($i = 0; $i < 26; $i++) {
            $digit = Str\search(self::CROCKFORD, $upper[$i]);
            if ($digit is null) return $ulid;
            $bits .= Str\pad_left(\decbin($digit), 5, '0');
        }
        $bits = Str\slice($bits, 2);
        $binary = '';
        for ($i = 0; $i < 16; $i++)
            $binary .= \chr(\bindec(Str\slice($bits, $i * 8, 8)) as int);
        return $binary;
    }
}
