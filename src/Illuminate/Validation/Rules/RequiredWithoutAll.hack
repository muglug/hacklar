namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Vec;
use type HackCompat\Validation\{RuleFields, RuleValueList};

// Laravel's Illuminate\Validation\Rules\RequiredWithoutAll.
final class RequiredWithoutAll
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The fields.
    protected vec<string> $fields;

    // Create a new rule instance.
    public function __construct(RuleFields $fields, string ...$rest) {
        $this->fields = RuleValueList::fields($fields, vec($rest));
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return Vec\concat(vec['required_without_all'], $this->fields);
    }
}
