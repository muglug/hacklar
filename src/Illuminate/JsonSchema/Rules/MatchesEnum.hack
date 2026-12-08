namespace Illuminate\JsonSchema\Rules;

use namespace HH\Lib\{C, Vec};
use type HackCompat\JsonSchema\SchemaValue;
use type Illuminate\Contracts\Validation\{
    ValidationFailCallback,
    ValidationRule,
};

// Laravel's Illuminate\JsonSchema\Rules\MatchesEnum.
final class MatchesEnum implements ValidationRule {
    // Create a new rule instance.
    public function __construct(protected vec<mixed> $values) {}

    // Run the validation rule.
    public function validate(
        string $attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void {
        if (!$this->matches($value)) {
            $fail('validation.in')->translate();
        }
    }

    // Determine if the value is one of the enumerated values.
    //
    // Values are compared strictly, since loose comparison treats "1" and
    // "01" (or true and any non-empty string or array) as equal.
    protected function matches(mixed $value): bool {
        if (!SchemaValue::isArray($value)) {
            return C\contains(
                Vec\filter(
                    $this->values,
                    $allowed ==> !SchemaValue::isArray($allowed),
                ),
                $value,
            );
        }

        $value = DistinctArrayItems::normalize($value);

        foreach ($this->values as $allowed) {
            if (
                SchemaValue::isArray($allowed) &&
                DistinctArrayItems::normalize($allowed) === $value
            ) {
                return true;
            }
        }

        return false;
    }
}
