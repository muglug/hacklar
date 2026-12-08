namespace Hacklar;

final class ValidationRule {
    public function __construct(
        public (function(mixed): ?string) $validate,
        public bool $implicit = false,
        public bool $nullable = false,
        public bool $bail = false,
    ) {}
}
