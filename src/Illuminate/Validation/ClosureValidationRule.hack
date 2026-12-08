namespace Illuminate\Validation;

use type Illuminate\Contracts\Validation\{
    Rule as RuleContract,
    RuleMessage,
    ValidationFailCallback,
    ValidatorAwareRule,
};

// The callback of a closure rule: the attribute, its value and the $fail
// callback. Laravel also passes the validator as a fourth argument; Hack
// closures take a fixed number of arguments, so a rule that needs the
// validator implements ValidatorAwareRule instead.
type ClosureValidationCallback = (function(
    string,
    mixed,
    ValidationFailCallback,
): void);

// Laravel's Illuminate\Validation\ClosureValidationRule. Laravel wraps any
// Closure in a rule list in this class; Hack rule lists already give
// (function(mixed): ?string) closures their own meaning, so Laravel-style
// closures are wrapped explicitly: new ClosureValidationRule($callback).
final class ClosureValidationRule implements RuleContract, ValidatorAwareRule {
    use \Illuminate\Translation\CreatesPotentiallyTranslatedStrings;

    // Indicates if the validation callback failed.
    public bool $failed = false;

    // Create a new Closure based validation rule.
    public function __construct(public ClosureValidationCallback $callback) {}

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        $this->failed = false;
        $this->forgetPendingStrings();

        ($this->callback)(
            $attribute,
            $value,
            (string $attribute, string ...$message) ==> {
                $this->failed = true;

                return $this->pendingPotentiallyTranslatedString(
                    $attribute,
                    $message[0] ?? null,
                );
            },
        );

        return !$this->failed;
    }

    // Get the validation error messages.
    public function message(): RuleMessage {
        return $this->pendingMessages();
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }
}
