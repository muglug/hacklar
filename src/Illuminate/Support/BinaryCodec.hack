namespace Illuminate\Support;

use namespace HH\Lib\{C, Str, Vec};

// A registered codec's encoder and decoder.
type BinaryCodecCustomCodec = shape(
    'encode' => (function(?string): ?string),
    'decode' => (function(?string): ?string),
);

/**
 * Laravel's Illuminate\Support\BinaryCodec. ramsey/uuid and Symfony's Ulid
 * are not ported, so values are strings only (not UuidInterface or Ulid
 * instances), and the uuid and ulid formats convert between the textual
 * and 16-byte forms here: a UUID's hex digits, as Uuid::fromString and
 * getBytes do, and a ULID's Crockford base32, as Ulid::fromString and
 * toBinary do.
 */
final abstract class BinaryCodec {
    const string ULID_ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

    private static dict<string, BinaryCodecCustomCodec> $customCodecs = dict[];

    // Register a custom codec.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function register(
        string $name,
        (function(?string): ?string) $encode,
        (function(?string): ?string) $decode,
    ): void {
        self::$customCodecs[$name] = shape(
            'encode' => $encode,
            'decode' => $decode,
        );
    }

    // Encode a value to binary.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function encode(?string $value, string $format): ?string {
        if (self::blank($value)) {
            return null;
        }
        $value as nonnull;

        $codec = self::$customCodecs[$format] ?? null;
        if ($codec is nonnull) {
            return $codec['encode']($value);
        }

        switch ($format) {
            case 'uuid':
                return
                    self::isBinary($value) ? $value : self::uuidToBytes($value);
            case 'ulid':
                return
                    self::isBinary($value) ? $value : self::ulidToBytes($value);
            default:
                throw new \InvalidArgumentException(
                    'Format ['.$format.'] is invalid.',
                );
        }
    }

    // Decode a binary value to string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function decode(?string $value, string $format): ?string {
        if (self::blank($value)) {
            return null;
        }
        $value as nonnull;

        $codec = self::$customCodecs[$format] ?? null;
        if ($codec is nonnull) {
            return $codec['decode']($value);
        }

        switch ($format) {
            case 'uuid':
                return self::bytesToUuid(
                    self::isBinary($value) ? $value : self::uuidToBytes($value),
                );
            case 'ulid':
                return self::bytesToUlid(
                    self::isBinary($value) ? $value : self::ulidToBytes($value),
                );
            default:
                throw new \InvalidArgumentException(
                    'Format ['.$format.'] is invalid.',
                );
        }
    }

    // Get all available format names.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function formats(): vec<string> {
        return Vec\unique(
            Vec\concat(vec['uuid', 'ulid'], Vec\keys(self::$customCodecs)),
        );
    }

    // Determine if the given value is binary data.
    public static function isBinary(mixed $value): bool {
        if (!($value is string) || $value === '') {
            return false;
        }

        if (Str\contains($value, "\0")) {
            return true;
        }

        return !\mb_check_encoding($value, 'UTF-8');
    }

    // Laravel's blank() for a nullable string.
    private static function blank(?string $value): bool {
        return $value is null || Str\trim($value) === '';
    }

    // Uuid::fromString($value)->getBytes(): the braces and URN prefixes
    // ramsey/uuid strips are stripped, and the rest must be a UUID.
    private static function uuidToBytes(string $value): string {
        $uuid = Str\replace_every(
            $value,
            dict[
                'urn:' => '',
                'uuid:' => '',
                'URN:' => '',
                'UUID:' => '',
                '{' => '',
                '}' => '',
            ],
        );
        if (!Str::isUuid($uuid)) {
            throw new \InvalidArgumentException('Invalid UUID string: '.$value);
        }
        return \hex2bin(Str\replace($uuid, '-', '')) as string;
    }

    // Uuid::fromBytes($bytes)->toString().
    private static function bytesToUuid(string $bytes): string {
        if (Str\length($bytes) !== 16) {
            throw new \InvalidArgumentException(
                '$bytes string should contain 16 characters.',
            );
        }
        $hex = \bin2hex($bytes) as string;
        return Str\join(
            vec[
                Str\slice($hex, 0, 8),
                Str\slice($hex, 8, 4),
                Str\slice($hex, 12, 4),
                Str\slice($hex, 16, 4),
                Str\slice($hex, 20, 12),
            ],
            '-',
        );
    }

    // Ulid::fromString($value)->toBinary() for a base32 ULID: 26
    // characters of 5 bits, the first of which holds only 3.
    private static function ulidToBytes(string $value): string {
        if (!Str::isUlid($value)) {
            throw new \InvalidArgumentException('Invalid ULID: "'.$value.'".');
        }
        $ulid = Str\uppercase($value);
        $bytes = '';
        $buffer = 0;
        // The first character's two high bits are zero.
        $bits = -2;
        for ($i = 0; $i < 26; $i++) {
            $buffer = ($buffer << 5) |
                (Str\search(self::ULID_ALPHABET, $ulid[$i]) as nonnull);
            $bits += 5;
            while ($bits >= 8) {
                $bits -= 8;
                $bytes .= \chr(($buffer >> $bits) & 0xFF);
                $buffer &= (1 << $bits) - 1;
            }
        }
        return $bytes;
    }

    // Ulid::fromBinary($bytes)->toString(): two zero bits, then the 128
    // bits of the bytes, 5 bits to a character.
    private static function bytesToUlid(string $bytes): string {
        if (Str\length($bytes) !== 16) {
            throw new \InvalidArgumentException(
                'Invalid binary ULID: "'.$bytes.'".',
            );
        }
        $ulid = '';
        $buffer = 0;
        $bits = 2;
        foreach (Str\chunk($bytes) as $byte) {
            $buffer = ($buffer << 8) | \ord($byte);
            $bits += 8;
            while ($bits >= 5) {
                $bits -= 5;
                $ulid .= self::ULID_ALPHABET[($buffer >> $bits) & 31];
                $buffer &= (1 << $bits) - 1;
            }
        }
        return $ulid;
    }
}
