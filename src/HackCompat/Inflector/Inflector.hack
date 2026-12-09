namespace HackCompat\Inflector;

/**
 * Doctrine Inflector's pluralize and singularize, each through a cached
 * ruleset (its CachedWordInflector over a RulesetInflector). The English
 * and Portuguese rules are ported; see English and Portuguese.
 */
final class Inflector {
    private dict<string, string> $singularCache = dict[];
    private dict<string, string> $pluralCache = dict[];

    public function __construct(
        private Ruleset $singularizer,
        private Ruleset $pluralizer,
    ) {}

    public function singularize(string $word): string {
        $cached = $this->singularCache[$word] ?? null;
        if ($cached is nonnull) return $cached;

        $singular = $this->singularizer->inflect($word);
        $this->singularCache[$word] = $singular;
        return $singular;
    }

    public function pluralize(string $word): string {
        $cached = $this->pluralCache[$word] ?? null;
        if ($cached is nonnull) return $cached;

        $plural = $this->pluralizer->inflect($word);
        $this->pluralCache[$word] = $plural;
        return $plural;
    }
}
