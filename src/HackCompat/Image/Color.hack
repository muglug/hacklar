namespace HackCompat\Image;

use namespace HH\Lib\{Regex, Str};

// A color as red, green and blue (0 to 255) and alpha (0 transparent to 1
// opaque).
type RgbaColor = shape(
    'red' => int,
    'green' => int,
    'blue' => int,
    'alpha' => float,
);

// Reads the background colors the drivers take: "#rgb", "#rrggbb" or
// "#rrggbbaa" with or without the "#", and "transparent".
final abstract class Color {
    // The color the string names.
    public static function parse(string $color): RgbaColor {
        $color = Str\lowercase(Str\trim($color));

        if ($color === 'transparent') {
            return shape(
                'red' => 255,
                'green' => 255,
                'blue' => 255,
                'alpha' => 0.0,
            );
        }

        $hex = Str\strip_prefix($color, '#');
        if (
            !Regex\matches($hex, re'/^([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/')
        ) {
            throw new \InvalidArgumentException(
                'Unable to read the color ['.$color.'].',
            );
        }

        if (Str\length($hex) === 3) {
            $hex = $hex[0].$hex[0].$hex[1].$hex[1].$hex[2].$hex[2];
        }

        return shape(
            'red' => (int)\hexdec(Str\slice($hex, 0, 2)),
            'green' => (int)\hexdec(Str\slice($hex, 2, 2)),
            'blue' => (int)\hexdec(Str\slice($hex, 4, 2)),
            'alpha' => Str\length($hex) === 8
                ? (float)\hexdec(Str\slice($hex, 6, 2)) / 255.0
                : 1.0,
        );
    }

    // The color as "#rrggbb".
    public static function hex(int $red, int $green, int $blue): string {
        return Str\format('#%02x%02x%02x', $red, $green, $blue);
    }
}
