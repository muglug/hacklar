namespace HackCompat\Validation;

use type Illuminate\Validation\Validator;

type CheckCallback = (function(Validator, string, mixed, vec<string>): bool);

// One of Laravel's named validation rules as a typed value, the way the
// Laravel Go `rule` package models them. PHP Laravel parses "max:255" and
// calls validateMax by name. Here the rule carries its Laravel name and
// parameters, which drive messages, hasRule() and the implicit, dependent,
// size and exclude rule lists, and a callback that runs the matching
// validateX method. Build checks with Rules, or construct one directly for a
// custom rule.
final class Check {
    public function __construct(
        public string $name,
        public vec<string> $parameters,
        private CheckCallback $passes,
        public ?string $message = null,
    ) {}

    // A copy that reports $text instead of the rule's default message.
    // Placeholders such as :attribute and :max are still replaced.
    public function withMessage(string $text): Check {
        return new Check($this->name, $this->parameters, $this->passes, $text);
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
