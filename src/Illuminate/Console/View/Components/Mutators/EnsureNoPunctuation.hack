namespace Illuminate\Console\View\Components\Mutators;

use namespace HH\Lib\Str;

final class EnsureNoPunctuation {
    // Ensures the given string does not end with punctuation.
    public function apply(string $string): string {
        if (\Illuminate\Support\Str::endsWith($string, vec['.', '?', '!', ':']))
            return Str\slice($string, 0, Str\length($string) - 1);
        return $string;
    }
}
