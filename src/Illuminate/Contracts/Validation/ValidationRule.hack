namespace Illuminate\Contracts\Validation;

use type Illuminate\Translation\PotentiallyTranslatedString;

// The $fail callback a rule calls with a message, or with an attribute and
// a message, as Laravel's Closure(string, ?string=) does. The message is
// variadic rather than optional, as Hakana does not accept calls that
// leave out an optional parameter of a function type; arguments past the
// second are ignored.
type ValidationFailCallback = (function(
    string,
    string...
): PotentiallyTranslatedString);

// Laravel's Illuminate\Contracts\Validation\ValidationRule. It extends the
// Hack-only RuleObject marker so a rule list (Hacklar\Rule) can hold it.
interface ValidationRule extends \HackCompat\Validation\RuleObject {
    // Run the validation rule.
    public function validate(
        string $attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void;
}
