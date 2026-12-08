namespace Illuminate\Console\View\Components\Mutators;

use namespace HH\Lib\Regex;

final class EnsureDynamicContentIsHighlighted {
    // Highlights the bracketed dynamic content within the given string.
    public function apply(string $string): string {
        return
            Regex\replace($string, re'/\[([^\]]+)\]/', '<options=bold>[$1]</>');
    }
}
