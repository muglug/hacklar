namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Vec;
use type HackCompat\Validation\{RuleFields, RuleValueList};

// Laravel's Illuminate\Validation\Rules\RequiredArrayKeys.
final class RequiredArrayKeys
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The keys.
    protected vec<string> $keys;

    // Create a new rule instance.
    public function __construct(RuleFields $keys, string ...$rest) {
        $this->keys = RuleValueList::fields($keys, vec($rest));
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return Vec\concat(vec['required_array_keys'], $this->keys);
    }
}
