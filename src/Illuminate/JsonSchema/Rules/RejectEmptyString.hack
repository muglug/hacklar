namespace Illuminate\JsonSchema\Rules;

use type Illuminate\Contracts\Validation\{
    ValidationFailCallback,
    ValidationRule,
};

// Laravel's Illuminate\JsonSchema\Rules\RejectEmptyString. Laravel marks it
// implicit with a public $implicit property; Hack has no dynamic property
// reads, so it implements HasImplicitFlag.
final class RejectEmptyString
    implements ValidationRule, \HackCompat\Validation\HasImplicitFlag {
    // Indicates whether the rule should be implicit.
    //
    // Laravel skips non-implicit rules for an empty string, so only an
    // implicit rule can refuse one.
    public bool $implicit = true;

    // Whether the rule runs for missing and empty values.
    public function implicit(): bool {
        return $this->implicit;
    }

    // Run the validation rule.
    public function validate(
        string $attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void {
        if ($value === '') {
            $fail('validation.filled')->translate();
        }
    }
}
