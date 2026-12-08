namespace Illuminate\Contracts\Validation;

// Laravel's Illuminate\Contracts\Validation\ParameterizedRule: a rule that
// gives its name and parameters directly, so the parser need not split
// its string form.
interface ParameterizedRule extends \HackCompat\Validation\StringableRule {
    // Get the rule name followed by its parameters.
    public function toArray(): vec<string>;
}
