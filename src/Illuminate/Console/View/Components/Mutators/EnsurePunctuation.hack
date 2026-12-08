namespace Illuminate\Console\View\Components\Mutators;

final class EnsurePunctuation {
    // Ensures the given string ends with punctuation.
    public function apply(string $string): string {
        if (
            \Illuminate\Support\Str::doesntEndWith(
                $string,
                vec['.', '?', '!', ':'],
            )
        )
            return $string.'.';
        return $string;
    }
}
