namespace Illuminate\Validation;

use namespace HH\Lib\Str;
use type Illuminate\Support\Fluent;

// A condition: a boolean, or a callback that receives the data.
case type ConditionalRulesCondition = bool | (function(Fluent): bool);

// Laravel's Illuminate\Validation\ConditionalRules, made by Rule::when()
// and Rule::unless(). Laravel also takes a closure that returns the rules;
// a rule list here already gives closures over the value their own
// meaning, so the rules are given directly.
final class ConditionalRules implements \HackCompat\Validation\RuleObject {
    // Create a new conditional rules instance.
    public function __construct(
        protected ConditionalRulesCondition $condition,
        protected RuleSet $rules,
        protected RuleSet $defaultRules = vec[],
    ) {}

    // Determine if the conditional rules should be added.
    public function passes(dict<arraykey, mixed> $data = dict[]): bool {
        $condition = $this->condition;
        return $condition is bool ? $condition : $condition(new Fluent($data));
    }

    // Get the rules.
    public function rules(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        dict<arraykey, mixed> $data = dict[],
    ): vec<\Hacklar\Rule> {
        return self::explode($this->rules);
    }

    // Get the default rules.
    public function defaultRules(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        dict<arraykey, mixed> $data = dict[],
    ): vec<\Hacklar\Rule> {
        return self::explode($this->defaultRules);
    }

    private static function explode(RuleSet $rules): vec<\Hacklar\Rule> {
        if ($rules is string) return vec(Str\split($rules, '|'));
        return $rules is vec<_> ? $rules : vec[$rules];
    }
}
