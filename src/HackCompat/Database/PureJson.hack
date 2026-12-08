namespace HackCompat\Database;

use namespace HH\Lib\{C, Str, Vec};

/**
 * A JSON encoder that runs in a pure context. Value casts return their
 * stored form from a pure set() (model attributes and dirty tracking
 * read it without side effects), and HHVM's json_encode needs the
 * default context. The output matches json_encode's default flags:
 * slashes and non-ASCII characters are escaped and lists of keys 0..n-1
 * encode as arrays.
 */
final abstract class PureJson {
    public static function encode(mixed $value)[]: string {
        if ($value is null) return 'null';
        if ($value is bool) return $value ? 'true' : 'false';
        if ($value is int) return (string)$value;
        if ($value is float) return self::float($value);
        if ($value is string) return self::string($value);
        if ($value is vec<_> || $value is keyset<_>)
            return '['.
                Str\join(Vec\map($value, $item ==> self::encode($item)), ',').
                ']';
        if ($value is dict<_, _>) {
            $keys = Vec\keys($value);
            if ($keys === Vec\range(0, C\count($keys) - 1) || C\is_empty($keys))
                return C\is_empty($keys)
                    ? '[]'
                    : '['.
                    Str\join(
                        Vec\map($value, $item ==> self::encode($item)),
                        ',',
                    ).
                    ']';
            $members = vec[];
            foreach ($value as $key => $item)
                $members[] = self::string((string)$key).':'.self::encode($item);
            return '{'.Str\join($members, ',').'}';
        }
        throw new \InvalidArgumentException('Value cannot be encoded as JSON');
    }

    private static function float(float $value)[]: string {
        if (\is_nan($value) || \is_infinite($value))
            throw new \InvalidArgumentException(
                'Inf and NaN cannot be JSON encoded',
            );
        $text = (string)$value;
        if (
            !Str\contains($text, '.') &&
            !Str\contains($text, 'e') &&
            !Str\contains($text, 'E')
        ) return $text.'.0';
        return $text;
    }

    private static function string(string $value)[]: string {
        $out = '"';
        $length = Str\length($value);
        $i = 0;
        while ($i < $length) {
            $byte = \ord($value[$i]);
            if ($byte < 0x80) {
                $char = $value[$i];
                $i++;
                if ($char === '"') {
                    $out .= '\\"';
                } else if ($char === '\\') {
                    $out .= '\\\\';
                } else if ($char === '/') {
                    $out .= '\\/';
                } else if ($char === "\n") {
                    $out .= '\\n';
                } else if ($char === "\r") {
                    $out .= '\\r';
                } else if ($char === "\t") {
                    $out .= '\\t';
                } else if ($char === "\x08") {
                    $out .= '\\b';
                } else if ($char === "\x0c") {
                    $out .= '\\f';
                } else if ($byte < 0x20) {
                    $out .= Str\format('\\u%04x', $byte);
                } else {
                    $out .= $char;
                }
                continue;
            }
            if ($byte >= 0xf0) {
                $count = 3;
                $code = $byte & 0x07;
            } else if ($byte >= 0xe0) {
                $count = 2;
                $code = $byte & 0x0f;
            } else if ($byte >= 0xc0) {
                $count = 1;
                $code = $byte & 0x1f;
            } else {
                throw
                    new \InvalidArgumentException('Malformed UTF-8 characters');
            }
            if ($i + $count >= $length)
                throw
                    new \InvalidArgumentException('Malformed UTF-8 characters');
            for ($j = 1; $j <= $count; $j++) {
                $next = \ord($value[$i + $j]);
                if (($next & 0xc0) !== 0x80)
                    throw new \InvalidArgumentException(
                        'Malformed UTF-8 characters',
                    );
                $code = ($code << 6) | ($next & 0x3f);
            }
            $i += $count + 1;
            if ($code >= 0x10000) {
                $code -= 0x10000;
                $out .= Str\format(
                    '\\u%04x\\u%04x',
                    0xd800 | ($code >> 10),
                    0xdc00 | ($code & 0x3ff),
                );
            } else {
                $out .= Str\format('\\u%04x', $code);
            }
        }
        return $out.'"';
    }
}
