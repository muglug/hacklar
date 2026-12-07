namespace Hacklar;

case type Rule = \Hacklar\ValidationRule
    | \HackCompat\Validation\Check
    | (function(mixed): ?string);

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
    public dict<arraykey, ValidationSelection> $children = dict[];
}
