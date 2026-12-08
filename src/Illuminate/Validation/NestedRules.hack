namespace Illuminate\Validation;

use type Illuminate\Contracts\Validation\{CompilableRules, CompiledRules};

// The rules a Rule::forEach() callback returns: rules for the attribute,
// or rules keyed by a path beneath it.
case type NestedRuleSet = RuleSet | dict<string, RuleSet>;

// The callback receives the value, the attribute, the flattened data and
// the parent of the attribute, as Laravel's does.
type NestedRulesCallback = (function(
    mixed,
    string,
    mixed,
    mixed,
): NestedRuleSet);

// Laravel's Illuminate\Validation\NestedRules, made by Rule::forEach().
final class NestedRules implements CompilableRules {
    // Create a new nested rule instance.
    public function __construct(protected NestedRulesCallback $callback) {}

    // Compile the callback into an array of rules.
    public function compile(
        string $attribute,
        mixed $value,
        mixed $data = null,
        mixed $context = null,
    ): CompiledRules {
        $rules = ($this->callback)($value, $attribute, $data, $context);

        return Rule::compile($attribute, $rules, $data);
    }
}
