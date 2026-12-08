namespace Illuminate\Console\View\Components;

use namespace HH\Lib\{Math, Regex, Str};

/**
 * A full-width yellow banner with the uppercased message centred between
 * padding lines, as Laravel's alert.php view renders it.
 */
final class Alert extends Component {
    public function render(
        string $string,
        int $verbosity = 0,
    ): Awaitable<void> {
        $string = $this->mutate($string, vec[
            (string $value) ==> (
                new Mutators\EnsureDynamicContentIsHighlighted()
            )->apply($value),
            (string $value) ==>
                (new Mutators\EnsurePunctuation())->apply($value),
            (string $value) ==>
                (new Mutators\EnsureRelativePaths())->apply($value),
        ]);
        $content = self::uppercase($string);
        $width =
            Math\maxva(self::terminalWidth() - 4, self::displayWidth($content));
        $left = Math\int_div($width - self::displayWidth($content), 2);
        $right = $width - self::displayWidth($content) - $left;
        $padding = $this->style(Str\repeat(' ', $width), 'bg=yellow;fg=black');
        $text = $this->style(
            Str\repeat(' ', $left).$content.Str\repeat(' ', $right),
            'bg=yellow;fg=black',
        );
        return $this->renderView(
            "\n  ".$padding."\n  ".$text."\n  ".$padding,
            $verbosity,
        );
    }

    // Uppercases the text outside the style tags, as Termwind's uppercase
    // class does.
    private static function uppercase(string $text): string {
        $parts = Regex\split($text, re'/(<[^>]*>)/');
        $tags = Regex\every_match($text, re'/<[^>]*>/');
        $out = '';
        foreach ($parts as $index => $part) {
            $out .= Str\uppercase($part);
            $tag = $tags[$index] ?? null;
            if ($tag is nonnull) $out .= $tag[0];
        }
        return $out;
    }
}
