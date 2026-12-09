namespace HackCompat\Inflector;

use namespace HH\Lib\{Str, Vec};

/**
 * One direction of Doctrine Inflector's rules (its Ruleset with the
 * RulesetInflector, Transformations, Patterns and Substitutions it
 * applies). A word matching an uninflected pattern is kept; an irregular
 * word is substituted, keeping an uppercase first letter; otherwise the
 * first regular pattern that matches is replaced; and a word nothing
 * matches is kept.
 */
final class Ruleset {
    private string $uninflected;
    private vec<(string, string)> $regular;

    /**
     * $regular lists Doctrine's patterns (delimited or not) with their
     * replacements, $uninflected the patterns of words left alone, and
     * $irregular maps lowercase words to their inflections.
     */
    public function __construct(
        vec<(string, string)> $regular,
        vec<string> $uninflected,
        private dict<string, string> $irregular,
    ) {
        // Like Doctrine's Pattern, a pattern given with its delimiter is
        // used as written; others are matched case-insensitively.
        $this->regular = Vec\map(
            $regular,
            $rule ==> tuple(
                Str\starts_with($rule[0], '/') ? $rule[0] : '/'.$rule[0].'/i',
                $rule[1],
            ),
        );
        $this->uninflected = '/^(?:'.Str\join($uninflected, '|').')$/i';
    }

    public function inflect(string $word): string {
        if ($word === '') return '';

        if (self::matches($this->uninflected, $word)) return $word;

        $inflected = $this->inflectIrregular($word);
        if ($inflected !== $word) return $inflected;

        foreach ($this->regular as list($regex, $replacement)) {
            if (self::matches($regex, $word)) {
                /* HAKANA_IGNORE[NonLiteralRegex] Doctrine's rule patterns. */
                return (string)\preg_replace($regex, $replacement, $word);
            }
        }

        return $word;
    }

    private function inflectIrregular(string $word): string {
        $lower = Str\lowercase($word);
        $to = $this->irregular[$lower] ?? null;
        if ($to is null) return $word;

        if ($lower[0] !== $word[0]) {
            return Str\uppercase(Str\slice($to, 0, 1)).Str\slice($to, 1);
        }

        return $to;
    }

    private static function matches(string $regex, string $word): bool {
        /* HAKANA_IGNORE[NonLiteralRegex] Doctrine's rule patterns. */
        return \preg_match($regex, $word) === 1;
    }
}
