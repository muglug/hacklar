namespace Illuminate\Validation;

use type Illuminate\Contracts\Validation\{
    DataAwareRule,
    Rule,
    RuleMessage,
    ValidationRule,
    ValidatorAwareRule,
};

// Laravel's Illuminate\Validation\InvokableValidationRule, which adapts a
// ValidationRule to the Rule contract. Laravel's deprecated InvokableRule
// contract is not ported: Hack cannot call an object's __invoke method. Laravel makes an
// implicit wrapper when the rule's public $implicit property is true; here
// the rule implements HackCompat\Validation\HasImplicitFlag, and the
// implicit wrapper is the named HackCompat\Validation\
// ImplicitInvokableValidationRule in place of Laravel's anonymous class.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Extended by the implicit wrapper, as in Laravel. */
class InvokableValidationRule implements Rule, ValidatorAwareRule {
    use \Illuminate\Translation\CreatesPotentiallyTranslatedStrings;

    // Indicates if the validation invokable failed.
    protected bool $failed = false;

    // The data under validation.
    protected dict<arraykey, mixed> $data = dict[];

    // Create a new explicit Invokable validation rule.
    protected function __construct(protected ValidationRule $invokable) {}

    // Create a new implicit or explicit Invokable validation rule.
    public static function make(
        ValidationRule $invokable,
    ): InvokableValidationRule {
        if (
            $invokable is \HackCompat\Validation\HasImplicitFlag &&
            $invokable->implicit()
        )
            return new \HackCompat\Validation\ImplicitInvokableValidationRule(
                $invokable,
            );

        return new InvokableValidationRule($invokable);
    }

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        $this->failed = false;
        $this->forgetPendingStrings();
        $validator = $this->validator;

        if ($this->invokable is DataAwareRule && $validator is nonnull)
            $this->invokable->setData($validator->getData());

        if ($this->invokable is ValidatorAwareRule && $validator is nonnull)
            $this->invokable->setValidator($validator);

        $fail = (string $attribute, string ...$message) ==> {
            $this->failed = true;

            return $this->pendingPotentiallyTranslatedString(
                $attribute,
                $message[0] ?? null,
            );
        };
        $this->invokable->validate($attribute, $value, $fail);

        return !$this->failed;
    }

    // Get the underlying invokable rule.
    public function invokable(): ValidationRule {
        return $this->invokable;
    }

    // Get the validation error messages.
    public function message(): RuleMessage {
        return $this->pendingMessages();
    }

    // Set the data under validation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setData(dict<arraykey, mixed> $data): this {
        $this->data = $data;

        return $this;
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }
}
