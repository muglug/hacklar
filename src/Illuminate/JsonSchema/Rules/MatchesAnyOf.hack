namespace Illuminate\JsonSchema\Rules;

use type Illuminate\Contracts\Validation\{
    ValidationFailCallback,
    ValidationRule,
    ValidatorAwareRule,
};
use type Illuminate\Validation\Validator;

// Laravel's Illuminate\JsonSchema\Rules\MatchesAnyOf. Laravel builds each
// branch's validator through the Validator facade; there is no facade
// here, so the rule is validator-aware and builds them with the outer
// validator's translator.
final class MatchesAnyOf implements ValidationRule, ValidatorAwareRule {
    // The validator performing the validation.
    protected ?Validator $validator = null;

    // Create a new rule instance with the rules for each branch, keyed under
    // "value".
    public function __construct(
        protected vec<dict<string, vec<\Hacklar\Rule>>> $branches,
    ) {}

    // Run the validation rule.
    public function validate(
        string $attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void {
        $translator = $this->validator?->getTranslator();

        foreach ($this->branches as $rules) {
            if (
                (new Validator($translator, dict['value' => $value], $rules))
                    ->passes()
            ) {
                return;
            }
        }

        $fail('validation.any_of')->translate();
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent ValidatorAwareRule API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }
}
