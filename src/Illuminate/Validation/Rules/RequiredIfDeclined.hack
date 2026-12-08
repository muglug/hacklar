namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\RequiredIfDeclined.
final class RequiredIfDeclined
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // Create a new rule instance.
    public function __construct(protected string $field) {}

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return vec['required_if_declined', $this->field];
    }
}
