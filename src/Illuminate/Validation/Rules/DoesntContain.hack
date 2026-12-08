namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Validation\{RuleValue, RuleValueList, RuleValues};

// Laravel's Illuminate\Validation\Rules\DoesntContain. The values are a list or
// other Traversable (such as a Collection), or given one by one.
final class DoesntContain implements \HackCompat\Validation\StringableRule {
    // The name of the rule.
    protected string $rule = 'doesnt_contain';

    // The accepted values.
    protected vec<RuleValue> $values;

    // Create a new doesnt_contain rule instance.
    public function __construct(RuleValues $values, RuleValue ...$rest) {
        $this->values = RuleValueList::values($values, vec($rest));
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        return $this->rule.
            ':'.
            Str\join(
                Vec\map(
                    $this->values,
                    $value ==> RuleValueList::quoted($value),
                ),
                ',',
            );
    }
}
