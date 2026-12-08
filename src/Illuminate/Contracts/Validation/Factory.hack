namespace Illuminate\Contracts\Validation;

use type Illuminate\Validation\{
    RuleSet,
    Validator,
    ValidatorExtension,
    ValidatorReplacer,
};

/**
 * Laravel's validator factory contract. make() returns the concrete
 * Validator, whose rule and message types the contract takes; extensions
 * and replacers are typed callbacks, as Hack cannot resolve "Class@method"
 * strings.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's validation factory contract. */
interface Factory {
    // Create a new Validator instance.
    public function make(
        dict<arraykey, mixed> $data,
        dict<string, RuleSet> $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): Validator;

    // Register a custom validator extension.
    public function extend(
        string $rule,
        ValidatorExtension $extension,
        ?string $message = null,
    ): void;

    // Register a custom implicit validator extension.
    public function extendImplicit(
        string $rule,
        ValidatorExtension $extension,
        ?string $message = null,
    ): void;

    // Register a custom validator message replacer.
    public function replacer(string $rule, ValidatorReplacer $replacer): void;
}
