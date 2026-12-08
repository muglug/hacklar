namespace HackCompat\View;

use type Illuminate\Contracts\Support\Htmlable;

/**
 * Laravel's e() helper: encode HTML special characters in a string.
 * Htmlable values pass through as their HTML. Laravel's helper also takes
 * a DeferringDisplayableValue and a BackedEnum; here other values convert
 * as string_value() does (null reads as the empty string).
 */
/* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
function e(mixed $value, bool $doubleEncode = true): string {
    if ($value is Htmlable) return $value->toHtml();
    return \htmlspecialchars(
        string_value($value),
        \ENT_QUOTES | \ENT_SUBSTITUTE,
        'UTF-8',
        $doubleEncode,
    );
}
