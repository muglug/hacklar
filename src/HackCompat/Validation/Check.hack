namespace HackCompat\Validation;

use type Illuminate\Validation\Validator;

type CheckCallback = (function(Validator, string, mixed, vec<string>): bool);

// One of Laravel's named validation rules as a typed value, the way the
// Laravel Go `rule` package models them. PHP Laravel parses "max:255" and
// calls validateMax by name. Here the rule carries its Laravel name and
// parameters, which drive messages, hasRule() and the implicit, dependent,
// size and exclude rule lists, and a callback that runs the matching
// validateX method. Rule strings and Laravel's rule objects become checks
// through ValidationRuleParser::toChecks(); build checks with Rules, or
// construct one directly for a custom rule.
final class Check {
    public function __construct(
        public string $name,
        public vec<string> $parameters,
        private CheckCallback $passes,
        public ?string $message = null,
        public ?\Illuminate\Contracts\Validation\Rule $customRule = null,
    ) {}

    // A Laravel Rule object (Rule, or a ValidationRule wrapped in
    // InvokableValidationRule) as a check named after its class, as
    // Laravel's failed() and custom messages key such rules. The Validator
    // runs it through validateUsingCustomRule().
    public static function custom(
        \Illuminate\Contracts\Validation\Rule $rule,
    ): Check {
        return new Check(
            $rule is \Illuminate\Validation\InvokableValidationRule
                ? \get_class($rule->invokable())
                : \get_class($rule),
            vec[],
            ($_, $attribute, $value, $_) ==> $rule->passes($attribute, $value),
            null,
            $rule,
        );
    }

    // A copy that reports $text instead of the rule's default message.
    // Placeholders such as :attribute and :max are still replaced.
    public function withMessage(string $text): Check {
        return new Check(
            $this->name,
            $this->parameters,
            $this->passes,
            $text,
            $this->customRule,
        );
    }

    public function passes(
        Validator $validator,
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        return ($this->passes)($validator, $attribute, $value, $parameters);
    }
}
