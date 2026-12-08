namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\Regex.
final class Regex implements \HackCompat\Validation\StringableRule {
    // Create a new regex rule instance.
    public function __construct(protected string $pattern) {}

    // Convert the rule to a validation string.
    public function __toString(): string {
        return 'regex:'.$this->pattern;
    }
}
