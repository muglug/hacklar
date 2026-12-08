namespace Illuminate\Validation\Rules;

use type HackCompat\Validation\{RuleCondition, RuleValueList};

// Laravel's Illuminate\Validation\Rules\ProhibitedUnless. The condition is a boolean
// or a callback returning one, which Laravel checks at runtime and Hack's
// types enforce.
final class ProhibitedUnless implements \HackCompat\Validation\StringableRule {
    // Create a new prohibited validation rule based on a condition.
    public function __construct(public RuleCondition $condition) {}

    // Convert the rule to a validation string.
    public function __toString(): string {
        return RuleValueList::holds($this->condition) ? '' : 'prohibited';
    }
}
