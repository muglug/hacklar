namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Validation\{RuleValue, RuleValueList, RuleValues};

// Laravel's Illuminate\Validation\Rules\ArrayKeys.
final class ArrayKeys implements \HackCompat\Validation\StringableRule {
    // The allowed keys.
    protected vec<RuleValue> $keys;

    // Create a new array keys rule instance.
    public function __construct(RuleValues $keys, RuleValue ...$rest) {
        $this->keys = RuleValueList::values($keys, vec($rest));
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        return 'array_keys:'.
            Str\join(
                Vec\map($this->keys, $key ==> RuleValueList::string($key)),
                ',',
            );
    }
}
