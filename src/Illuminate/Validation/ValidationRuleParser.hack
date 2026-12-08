namespace Illuminate\Validation;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Validation\{
    CompilableRules,
    CompiledRules,
    ParameterizedRule,
    Rule as RuleContract,
    ValidationRule,
};
use type Illuminate\Support\{Arr, Str as SupportStr};

// An attribute's rules: one rule, such as "required|max:5" or Rule::in(),
// or a list of rules.
case type RuleSet = \Hacklar\Rule | vec<\Hacklar\Rule>;

// A rule that parse() reads: a rule string, a ParameterizedRule, or
// Laravel's array form such as vec['min', 3].
case type ParsableRule = string | ParameterizedRule | vec<arraykey>;

// Laravel's Illuminate\Validation\ValidationRuleParser. explode() expands
// wildcard attributes and conditional, nested and stringable rules into
// lists of rule strings and rule objects as Laravel's does. The Validator
// expands wildcards itself, and uses explodeExplicitRule() (public here)
// and toChecks() to turn an attribute's rules into Check values: each
// string is parsed and mapped to the Check that runs the named
// validate{Rule} method through HackCompat\Validation\Rules::fromName(),
// and each Rule object is wrapped by Check::custom().
final class ValidationRuleParser {
    // The implicit attributes.
    public dict<string, vec<string>> $implicitAttributes = dict[];

    // Create a new validation rule parser.
    public function __construct(public dict<arraykey, mixed> $data) {}

    // Parse the human-friendly rules into a full rules array for the
    // validator.
    public function explode(dict<string, RuleSet> $rules): CompiledRules {
        $this->implicitAttributes = dict[];

        $rules = $this->explodeRules($rules);

        return shape(
            'rules' => $rules,
            'implicitAttributes' => $this->implicitAttributes,
        );
    }

    // Explode the rules into an array of explicit rules.
    protected function explodeRules(
        dict<string, RuleSet> $rules,
    ): dict<string, vec<\Hacklar\Rule>> {
        $results = dict[];
        $wildcards = vec[];
        foreach ($rules as $key => $rule) {
            if (Str\contains($key, '*')) {
                $wildcards[] = tuple($key, $rule);
            } else {
                $results[$key] = $this->explodeExplicitRule($rule, $key);
            }
        }
        foreach ($wildcards as list($key, $rule)) {
            $this->explodeWildcardRules(inout $results, $key, vec[$rule]);
        }

        return $results;
    }

    // Explode the explicit rule into an array if necessary.
    public function explodeExplicitRule(
        RuleSet $rule,
        string $attribute,
    ): vec<\Hacklar\Rule> {
        if ($rule is string) return vec(Str\split($rule, '|'));

        if (!($rule is vec<_>)) {
            if (self::isSplitRule($rule)) return self::splitRule($rule);
            return $this->prepareRule($rule, $attribute);
        }

        $rules = vec[];
        foreach ($rule as $value) {
            $rules = Vec\concat(
                $rules,
                self::isSplitRule($value)
                    ? self::splitRule($value)
                    : $this->prepareRule($value, $attribute),
            );
        }

        return $rules;
    }

    // Whether the rule is one Laravel stringifies and splits on "|":
    // ArrayRule, Date, Numeric and StringRule, which hold several rules.
    private static function isSplitRule(\Hacklar\Rule $rule): bool {
        return $rule is Rules\ArrayRule ||
            $rule is Rules\Date ||
            $rule is Rules\Numeric ||
            $rule is Rules\StringRule;
    }

    private static function splitRule(\Hacklar\Rule $rule): vec<\Hacklar\Rule> {
        invariant(
            $rule is \HackCompat\Validation\StringableRule,
            'Split rules are stringable',
        );
        return vec(Str\split($rule->__toString(), '|'));
    }

    // Prepare the given rule for the Validator.
    protected function prepareRule(
        \Hacklar\Rule $rule,
        string $attribute,
    ): vec<\Hacklar\Rule> {
        if ($rule is ValidationRule)
            $rule = InvokableValidationRule::make($rule);

        if (!($rule is \HackCompat\Validation\RuleObject))
            return vec[$rule];

        if (
            $rule is RuleContract ||
            $rule is ParameterizedRule ||
            ($rule is Rules\Exists && $rule->queryConditions()) ||
            ($rule is Rules\Unique && $rule->queryConditions())
        )
            return vec[$rule];

        if ($rule is CompilableRules) {
            return $rule->compile(
                $attribute,
                $this->data[$attribute] ?? null,
                Arr::dot($this->data),
                $this->data,
            )['rules'][$attribute] ??
                vec[];
        }

        if ($rule is \HackCompat\Validation\StringableRule)
            return vec[$rule->__toString()];

        throw new \InvalidArgumentException(
            'The rule '.
            \get_class($rule).
            ' must be expanded with '.
            'ValidationRuleParser::filterConditionalRules first.',
        );
    }

    // Define a set of rules that apply to each element in an array
    // attribute.
    protected function explodeWildcardRules(
        inout dict<string, vec<\Hacklar\Rule>> $results,
        string $attribute,
        vec<RuleSet> $rules,
    ): void {
        $pattern = '/^'.
            Str\replace(
                \preg_quote($attribute, '/') as string,
                '\\*',
                '[^\\.]*',
            ).
            '\\z/';

        $data =
            ValidationData::initializeAndGatherData($attribute, $this->data);

        foreach ($data as $key => $value) {
            $key = (string)$key;
            /* HAKANA_IGNORE[NonLiteralRegex] Laravel's wildcard pattern. */
            if (
                !SupportStr::startsWith($key, $attribute) &&
                \preg_match($pattern, $key) !== 1
            )
                continue;
            foreach ($rules as $rule) {
                if ($rule is CompilableRules) {
                    $context = Arr::get(
                        $this->data,
                        SupportStr::beforeLast($key, '.'),
                    );

                    $compiled = $rule->compile($key, $value, $data, $context);

                    $implicit = $compiled['implicitAttributes'];
                    foreach ($this->implicitAttributes as $name => $keys) {
                        $implicit[$name] =
                            Vec\concat($implicit[$name] ?? vec[], $keys);
                    }
                    $implicit[$attribute] =
                        Vec\concat($implicit[$attribute] ?? vec[], vec[$key]);
                    $this->implicitAttributes = $implicit;

                    foreach (
                        $compiled['rules'] as
                            $compiledAttribute => $compiledRules
                    ) {
                        $this->mergeRulesForAttributeInto(
                            inout $results,
                            $compiledAttribute,
                            $compiledRules,
                        );
                    }
                } else {
                    $keys = $this->implicitAttributes[$attribute] ?? vec[];
                    $keys[] = $key;
                    $this->implicitAttributes[$attribute] = $keys;

                    $this->mergeRulesForAttributeInto(
                        inout $results,
                        $key,
                        $rule,
                    );
                }
            }
        }
    }

    // Merge additional rules into a given attribute.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mergeRules(
        dict<string, RuleSet> $results,
        string $attribute,
        RuleSet $rules = vec[],
    ): dict<string, vec<\Hacklar\Rule>> {
        $merged = dict[];
        foreach ($results as $key => $value) {
            $merged[$key] = $this->explodeExplicitRule($value, $key);
        }
        $this->mergeRulesForAttributeInto(inout $merged, $attribute, $rules);

        return $merged;
    }

    // Merge additional rules into a given attribute by reference.
    private function mergeRulesForAttributeInto(
        inout dict<string, vec<\Hacklar\Rule>> $results,
        string $attribute,
        RuleSet $rules,
    ): void {
        $merge = $this->explodeExplicitRule($rules, '0');

        $results[$attribute] =
            Vec\concat($results[$attribute] ?? vec[], $merge);
    }

    // Extract the rule name and parameters from a rule.
    public static function parse(ParsableRule $rule): (string, vec<string>) {
        if ($rule is ParameterizedRule) $rule = $rule->toArray();

        $parsed = $rule is string
            ? self::parseStringRule($rule)
            : self::parseArrayRule($rule);

        return tuple(self::normalizeRule($parsed[0]), $parsed[1]);
    }

    // Parse an array based rule.
    protected static function parseArrayRule(
        vec<arraykey> $rule,
    ): (string, vec<string>) {
        return tuple(
            SupportStr::studly(Str\trim((string)($rule[0] ?? ''))),
            Vec\map(Vec\drop($rule, 1), $parameter ==> (string)$parameter),
        );
    }

    // Parse a string based rule.
    protected static function parseStringRule(
        string $rule,
    ): (string, vec<string>) {
        $parameters = vec[];

        // The format for specifying validation rules and parameters follows an
        // easy {rule}:{parameters} formatting convention. For instance the
        // rule "Max:3" states that the value may only be three letters.
        if (Str\contains($rule, ':')) {
            list($rule, $parameter) = Str\split($rule, ':', 2);

            $parameters = self::parseParameters($rule, $parameter);
        }

        return tuple(SupportStr::studly(Str\trim($rule)), $parameters);
    }

    // Parse a parameter list.
    protected static function parseParameters(
        string $rule,
        string $parameter,
    ): vec<string> {
        return self::ruleIsRegex($rule)
            ? vec[$parameter]
            : Vec\map(\str_getcsv($parameter), $value ==> (string)$value);
    }

    // Determine if the rule is a regular expression.
    protected static function ruleIsRegex(string $rule): bool {
        return C\contains(
            vec['regex', 'not_regex', 'notregex'],
            Str\lowercase($rule),
        );
    }

    // Normalizes a rule so that we can accept short types.
    protected static function normalizeRule(string $rule): string {
        switch ($rule) {
            case 'Int':
                return 'Integer';
            case 'Bool':
                return 'Boolean';
            default:
                return $rule;
        }
    }

    // Expand the conditional rules in the given array of rules.
    public static function filterConditionalRules(
        dict<string, RuleSet> $rules,
        dict<arraykey, mixed> $data = dict[],
    ): dict<string, RuleSet> {
        $results = dict[];
        foreach ($rules as $attribute => $attributeRules) {
            if ($attributeRules is ConditionalRules) {
                $results[$attribute] = Vec\filter(
                    $attributeRules->passes($data)
                        ? $attributeRules->rules($data)
                        : $attributeRules->defaultRules($data),
                    $rule ==> $rule !== '',
                );
                continue;
            }
            if (!($attributeRules is vec<_>)) {
                $results[$attribute] = $attributeRules;
                continue;
            }
            $expanded = vec[];
            foreach ($attributeRules as $rule) {
                if (!($rule is ConditionalRules)) {
                    $expanded[] = $rule;
                    continue;
                }
                $expanded = Vec\concat(
                    $expanded,
                    $rule->passes($data)
                        ? $rule->rules($data)
                        : $rule->defaultRules($data),
                );
            }
            $results[$attribute] = $expanded;
        }
        return $results;
    }

    // The Check values the Validator runs for the exploded rules of one
    // attribute: rule strings and ParameterizedRules become the named
    // Laravel rule, Rule objects are wrapped, empty rules are dropped, and
    // Checks and typed Hacklar rules are kept.
    public static function toChecks(
        vec<\Hacklar\Rule> $rules,
    ): vec<\Hacklar\Rule> {
        $checks = vec[];
        foreach ($rules as $rule) {
            if ($rule is string || $rule is ParameterizedRule) {
                list($name, $parameters) = self::parse($rule);
                if ($name === '') continue;
                $checks[] =
                    \HackCompat\Validation\Rules::fromName($name, $parameters);
            } else if ($rule is RuleContract) {
                $checks[] = \HackCompat\Validation\Check::custom($rule);
            } else if ($rule is \HackCompat\Validation\RuleObject) {
                throw new \InvalidArgumentException(
                    'The rule '.\get_class($rule).' must be exploded first.',
                );
            } else {
                $checks[] = $rule;
            }
        }
        return $checks;
    }
}
