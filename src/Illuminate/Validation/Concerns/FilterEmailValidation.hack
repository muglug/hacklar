namespace Illuminate\Validation\Concerns;

use namespace HH\Lib\{Regex, Str};

/**
 * Laravel's FilterEmailValidation: the email rule's "filter" and
 * "filter_unicode" checks, PHP's FILTER_VALIDATE_EMAIL. Laravel's
 * implements egulias' EmailValidation, which is not ported, so isValid()
 * takes only the address (no EmailLexer). HHVM's filter extension has no
 * FILTER_FLAG_EMAIL_UNICODE, so with that flag (FLAG_EMAIL_UNICODE here,
 * PHP's value) a UTF-8 local part is checked with each non-ASCII
 * character read as a letter, as PHP's unicode filter allows them there.
 */
<<__ConsistentConstruct>>
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class is open to subclasses. */
class FilterEmailValidation {
    // PHP's FILTER_FLAG_EMAIL_UNICODE.
    const int FLAG_EMAIL_UNICODE = 1048576;

    // Create a new validation instance, with the filter flags.
    public function __construct(protected ?int $flags = null) {}

    // Create a new instance which allows any unicode characters in
    // local-part.
    <<__NeedsConcrete>>
    public static function unicode(): this {
        return new static(static::FLAG_EMAIL_UNICODE);
    }

    // Returns true if the given email is valid.
    public function isValid(string $email): bool {
        $flags = $this->flags ?? 0;
        if (($flags & static::FLAG_EMAIL_UNICODE) === 0)
            return
                \filter_var($email, \FILTER_VALIDATE_EMAIL, $flags) !== false;
        $at = Str\search_last($email, '@');
        if ($at is null || !\mb_check_encoding($email, 'UTF-8')) return false;
        $ascii = Regex\replace(
            Str\slice($email, 0, $at),
            re"/[^\\x00-\\x7F]/u",
            'a',
        ).
            Str\slice($email, $at);
        return \filter_var(
            $ascii,
            \FILTER_VALIDATE_EMAIL,
            $flags & ~static::FLAG_EMAIL_UNICODE,
        ) !==
            false;
    }

    // Returns the validation error, which this check never reports.
    public function getError(): null {
        return null;
    }

    // Returns the validation warnings, which this check never reports.
    public function getWarnings(): vec<string> {
        return vec[];
    }
}
