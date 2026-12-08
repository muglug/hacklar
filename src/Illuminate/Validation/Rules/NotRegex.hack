namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\NotRegex.
final class NotRegex implements \HackCompat\Validation\StringableRule {
    // Create a new not_regex rule instance.
    public function __construct(protected string $pattern) {}

    // Convert the rule to a validation string.
    public function __toString(): string {
        return 'not_regex:'.$this->pattern;
    }
}
