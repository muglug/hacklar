namespace Illuminate\Validation\Rules;

use type Illuminate\Contracts\Validation\{
    Rule,
    RuleMessage,
    ValidatorAwareRule,
};
use type Illuminate\Support\Arr;
use type Illuminate\Validation\{NestedRuleSet, Validator};

// Laravel's Illuminate\Validation\Rules\AnyOf: passes when the value passes
// any one of the rule sets. A rule set keyed by attribute (a dict) checks
// the fields of an array value. Laravel builds each nested validator
// through the Validator facade; here it is constructed directly with the
// outer validator's translator, custom messages and attribute names.
final class AnyOf implements Rule, ValidatorAwareRule {
    // The validator performing the validation.
    protected ?Validator $validator = null;

    // Sets the validation rules to match against.
    public function __construct(protected vec<NestedRuleSet> $rules) {}

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        $outer = $this->validator;
        invariant($outer is nonnull, 'AnyOf needs the validator.');

        foreach ($this->rules as $rule) {
            if ($rule is dict<_, _>) {
                $data = $value is dict<_, _> && Arr::isAssoc($value)
                    ? $value
                    : dict[0 => $value];
                $rules = $rule;
            } else {
                $data = dict[0 => $value];
                $rules = dict['0' => $rule];
            }

            $validator = new Validator(
                $outer->getTranslator(),
                $data,
                $rules,
                $outer->customMessages,
                $outer->customAttributes,
            );

            if ($validator->passes()) return true;
        }

        return false;
    }

    // Get the validation error messages.
    public function message(): RuleMessage {
        $validator = $this->validator;
        invariant($validator is nonnull, 'AnyOf needs the validator.');
        $message = $validator->getTranslator()->get('validation.any_of');

        return $message === 'validation.any_of' || !($message is string)
            ? vec['The :attribute field is invalid.']
            : $message;
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent ValidatorAwareRule API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }
}
