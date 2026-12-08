namespace Hacklar;

case type Rule = \Hacklar\ValidationRule
    | \HackCompat\Validation\Check
    | (function(mixed): ?string)
    | string
    | \HackCompat\Validation\RuleObject;

final class ValidationRule {
    public function __construct(
        public (function(mixed): ?string) $validate,
        public bool $implicit = false,
        public bool $nullable = false,
        public bool $bail = false,
    ) {}
}

// A rule declaration marks its concrete path even if the value is absent.
final class ValidationSelection {
    public bool $selected = false;
    // Whether a declaration has Laravel's array or list rule, whose
    // unvalidated keys validated() leaves out when the validator's
    // excludeUnvalidatedArrayKeys is on.
    public bool $arrayRule = false;
    // Whether a declaration has a typed rule, such as Validator::listOf(),
    // whose unvalidated keys validated() always leaves out.
    public bool $typedRule = false;
    public dict<arraykey, ValidationSelection> $children = dict[];
}
