namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\ExcludeWith.
final class ExcludeWith
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // Create a new rule instance.
    public function __construct(protected string $anotherField) {}

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return vec['exclude_with', $this->anotherField];
    }
}
