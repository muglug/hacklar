namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Validation\{RuleValue, RuleValueList, RuleValues};

// Laravel's Illuminate\Validation\Rules\ArrayRule, made by Rule::array().
final class ArrayRule implements \HackCompat\Validation\StringableRule {
    // The accepted keys.
    protected vec<RuleValue> $keys;

    // The constraints for the array rule.
    protected vec<string> $constraints = vec[];

    // Create a new array rule instance.
    public function __construct(?RuleValues $keys = null, RuleValue ...$rest) {
        $this->keys =
            $keys is null ? vec[] : RuleValueList::values($keys, vec($rest));
    }

    // The array must have a size between the given min and max.
    public function between(int $min, int $max): this {
        return $this->addRule('between:'.(string)$min.','.(string)$max);
    }

    // The array must have exactly the given number of items.
    public function exactly(int $value): this {
        return $this->addRule('size:'.(string)$value);
    }

    // The array must have at most the given number of items.
    public function max(int $value): this {
        return $this->addRule('max:'.(string)$value);
    }

    // The array must have at least the given number of items.
    public function min(int $value): this {
        return $this->addRule('min:'.(string)$value);
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        return Str\join(
            Vec\unique(Vec\concat(vec[$this->arrayRule()], $this->constraints)),
            '|',
        );
    }

    // Get the array rule with its keys.
    protected function arrayRule(): string {
        if (C\is_empty($this->keys)) return 'array';

        return 'array:'.
            Str\join(
                Vec\map($this->keys, $key ==> RuleValueList::string($key)),
                ',',
            );
    }

    // Add custom rules to the validation rules array.
    protected function addRule(\HackCompat\Validation\RuleFields $rules): this {
        $this->constraints = Vec\concat(
            $this->constraints,
            $rules is string ? vec[$rules] : vec($rules),
        );

        return $this;
    }
}
