namespace Illuminate\Validation\Rules;

use type HackCompat\Validation\{RuleCondition, RuleValueList};

// Laravel's Illuminate\Validation\Rules\RequiredUnless. The condition is a boolean
// or a callback returning one, which Laravel checks at runtime and Hack's
// types enforce. Null reads as false.
final class RequiredUnless implements \HackCompat\Validation\StringableRule {
    // The condition that validates the attribute.
    public RuleCondition $condition;

    // Create a new required validation rule based on a condition.
    public function __construct(?RuleCondition $condition) {
        $this->condition = $condition ?? false;
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        return RuleValueList::holds($this->condition) ? '' : 'required';
    }
}
