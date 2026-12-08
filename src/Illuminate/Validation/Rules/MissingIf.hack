namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Vec;
use type HackCompat\Validation\{RuleValue, RuleValueList, RuleValues};

// Laravel's Illuminate\Validation\Rules\MissingIf.
final class MissingIf
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The values of the other field.
    protected vec<RuleValue> $values;

    // Create a new validation rule instance.
    public function __construct(
        protected string $anotherField,
        RuleValues $values,
        RuleValue ...$rest
    ) {
        $this->values = RuleValueList::values($values, vec($rest));
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return Vec\concat(
            vec['missing_if', $this->anotherField],
            Vec\map($this->values, $value ==> RuleValueList::dependent($value)),
        );
    }
}
