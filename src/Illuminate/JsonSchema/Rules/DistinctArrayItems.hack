namespace Illuminate\JsonSchema\Rules;

use namespace HH\Lib\{C, Vec};
use type HackCompat\JsonSchema\SchemaValue;
use type Illuminate\Contracts\Validation\{
    ValidationFailCallback,
    ValidationRule,
};

// Laravel's Illuminate\JsonSchema\Rules\DistinctArrayItems.
final class DistinctArrayItems implements ValidationRule {
    // Run the validation rule.
    //
    // Laravel's "distinct" rule does not compare array items, so this rule
    // compares them by content.
    public function validate(
        string $attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void {
        $items = Vec\map(
            Vec\filter(
                SchemaValue::isArray($value)
                    ? SchemaValue::values($value)
                    : vec[],
                $item ==> SchemaValue::isArray($item),
            ),
            $item ==> self::normalize($item),
        );

        foreach ($items as $index => $item) {
            if (C\contains(Vec\drop($items, $index + 1), $item)) {
                $fail('validation.distinct')->translate();

                return;
            }
        }
    }

    // Sort the keys of every object in the value so that key order does not
    // affect strict comparison.
    public static function normalize(mixed $value): mixed {
        return SchemaValue::normalize($value);
    }
}
