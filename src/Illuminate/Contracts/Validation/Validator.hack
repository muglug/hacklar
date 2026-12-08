namespace Illuminate\Contracts\Validation;

use type Illuminate\Validation\{AfterValidationCallbacks, RuleSet};

/**
 * Laravel's validator contract. sometimes() takes the rules to add and a
 * callback over the input data that adds them when it returns true; the
 * messages are the Support MessageBag.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's validator contract. */
interface Validator extends \Illuminate\Contracts\Support\MessageProvider {
    // Run the validator's rules against its data.
    public function validate(): dict<arraykey, mixed>;

    // Get the attributes and values that were validated.
    public function validated(): dict<arraykey, mixed>;

    // Determine if the data fails the validation rules.
    public function fails(): bool;

    // Get the failed validation rules.
    public function failed(): dict<string, dict<string, vec<string>>>;

    // Add conditions to a given field based on a callback.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function sometimes(
        string $attribute,
        RuleSet $rules,
        (function(dict<arraykey, mixed>): bool) $callback,
    ): this;

    // Add an after validation callback.
    public function after(AfterValidationCallbacks $callback): this;

    // Get all of the validation error messages.
    public function errors(): \Illuminate\Support\MessageBag;
}
