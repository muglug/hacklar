namespace Illuminate\Contracts\Validation;

// A rule's message: one string, a list of messages for the attribute, or
// messages keyed by attribute. Null or empty falls back to the rule's
// class name, as in Laravel.
case type RuleMessage = string | vec<string> | dict<arraykey, string> | null;

// Laravel's Illuminate\Contracts\Validation\Rule.
interface Rule extends \HackCompat\Validation\RuleObject {
    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool;

    // Get the validation error message.
    public function message(): RuleMessage;
}
