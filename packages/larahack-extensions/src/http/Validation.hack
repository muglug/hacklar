namespace Lara;

use namespace HH\Lib\{C, Str};
case type Rule = \Lara\ValidationRule | (function(mixed): ?string);

final class ValidationRule {
    public function __construct(
        public (function(mixed): ?string) $validate,
        public bool $implicit = false,
        public bool $nullable = false,
    ) {}
}
