namespace Illuminate\Contracts\Validation;

use type Illuminate\Translation\PotentiallyTranslatedString;

// The $fail callback a rule calls with a message, or with an attribute and
// a message, as Laravel's Closure(string, ?string=) does.
type ValidationFailCallback = (function(
    string,
    optional string,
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
