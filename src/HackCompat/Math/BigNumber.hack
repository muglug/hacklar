namespace HackCompat\Math;

use namespace HH\Lib\{Math, Regex, Str};

// The exact comparison of brick/math's BigNumber, which Laravel's size
// rules use, for decimal strings such as "1.88888888888888888889" or
// "5.55e-1" that floats would round.
final class BigNumber {
    // -1, 0 or 1 as $first is less than, equal to or greater than $second,
    // or null when either is not a number BigNumber::of() reads.
    public static function compare(string $first, string $second): ?int {
        $a = self::parse($first);
        $b = self::parse($second);
        if ($a is null || $b is null) return null;
        list($signA, $digitsA, $orderA) = $a;
        list($signB, $digitsB, $orderB) = $b;
        if ($signA !== $signB) return $signA < $signB ? -1 : 1;
        if ($signA === 0) return 0;
        $magnitude = $orderA <=> $orderB;
        if ($magnitude === 0) {
            $length = Math\maxva(Str\length($digitsA), Str\length($digitsB));
            // Byte order, as <=> reads digit strings as (rounded) numbers.
            $magnitude = Str\compare(
                Str\pad_right($digitsA, $length, '0'),
                Str\pad_right($digitsB, $length, '0'),
            );
        }
        return $signA * ($magnitude <=> 0);
    }

    // The sign, the significant digits without leading or trailing zeros,
    // and the power of ten just above the first of them.
    private static function parse(string $value): ?(int, string, int) {
        $match = Regex\first_match(
            $value,
            re"/^([+-]?)(\d*)\.?(\d*)(?:[eE]([+-]?\d+))?\z/",
        );
        if ($match is null || ($match[2] === '' && $match[3] === ''))
            return null;
        $digits = $match[2].$match[3];
        $exponent = (int)$match[4];
        $order = Str\length($match[2]) + $exponent;
        $trimmed = Str\trim_left($digits, '0');
        if ($trimmed === '') return tuple(0, '', 0);
        $order -= Str\length($digits) - Str\length($trimmed);
        return tuple(
            $match[1] === '-' ? -1 : 1,
            Str\trim_right($trimmed, '0'),
            $order,
        );
    }
}
