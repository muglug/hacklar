namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\InArray.
final class InArray
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // Create a new rule instance.
    public function __construct(protected string $otherField) {}

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return vec['in_array', $this->otherField];
    }
}
