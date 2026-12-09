namespace Illuminate\Support;

use namespace HH\Lib\{C, Math, Str as HStr};
use type HackCompat\Inflector\{English, Inflector, Portuguese};

// Laravel's int|array|\Countable counts: an array or a Countable (such
// as a Collection) counts its items.
case type PluralCount = int | AnyArray<arraykey, mixed> | \Countable;

/**
 * Laravel's Illuminate\Support\Pluralizer. Doctrine's inflector is
 * HackCompat\Inflector, which ports the English and Portuguese rules, so
 * useLanguage() accepts 'english' and 'portuguese'.
 */
final class Pluralizer {
    // The cached inflector instance.
    private static ?Inflector $inflector = null;

    // The language that should be used by the inflector.
    private static string $language = 'english';

    // Uncountable non-nouns word forms. Contains words supported by
    // Doctrine/Inflector/Rules/English/Uninflected.php.
    public static vec<string> $uncountable = vec[
        'recommended',
        'related',
    ];

    // Get the plural form of an English word.
    public static function plural(
        string $value,
        PluralCount $count = 2,
    ): string {
        $count = self::count($count);

        if (
            Math\abs($count) === 1 ||
            self::uncountable($value) ||
            \preg_match('/^(.*)[A-Za-z0-9\x{0080}-\x{FFFF}]$/u', $value) !== 1
        ) {
            return $value;
        }

        $plural = self::inflector()->pluralize($value);

        return self::matchCase($plural, $value);
    }

    // Get the singular form of an English word.
    public static function singular(string $value): string {
        $singular = self::inflector()->singularize($value);

        return self::matchCase($singular, $value);
    }

    // Determine if the given value is uncountable.
    protected static function uncountable(string $value): bool {
        return C\contains(self::$uncountable, HStr\lowercase($value));
    }

    // Attempt to match the case on two strings.
    protected static function matchCase(
        string $value,
        string $comparison,
    ): string {
        $functions = vec[
            (string $s) ==> Str::lower($s),
            (string $s) ==> Str::upper($s),
            (string $s) ==> HStr\capitalize($s),
            (string $s) ==> HStr\capitalize_words($s),
        ];

        foreach ($functions as $function) {
            if ($function($comparison) === $comparison) {
                return $function($value);
            }
        }

        return $value;
    }

    // Get the inflector instance.
    public static function inflector(): Inflector {
        $inflector = self::$inflector;
        if ($inflector is null) {
            $inflector = self::$language === 'portuguese'
                ? new Inflector(
                    Portuguese::singularRuleset(),
                    Portuguese::pluralRuleset(),
                )
                : new Inflector(
                    English::singularRuleset(),
                    English::pluralRuleset(),
                );
            self::$inflector = $inflector;
        }

        return $inflector;
    }

    // Specify the language that should be used by the inflector. Only
    // the English and Portuguese rules are ported.
    public static function useLanguage(string $language): void {
        if ($language !== 'english' && $language !== 'portuguese') {
            throw new \InvalidArgumentException(
                'Only the english and portuguese inflectors are ported, not '.
                $language.
                '.',
            );
        }

        self::$language = $language;
        self::$inflector = null;
    }

    // An int, or the number of items in an array or Countable.
    private static function count(PluralCount $count): int {
        if ($count is int) return $count;
        if ($count is \Countable) return $count->count();
        return C\count($count);
    }
}
