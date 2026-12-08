namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Vec;
use type Illuminate\Auth\Access\Gate;
use type Illuminate\Contracts\Validation\{
    Rule as RuleContract,
    RuleMessage,
    ValidatorAwareRule,
};
use type Illuminate\Validation\Validator;

// Laravel's Illuminate\Validation\Rules\Can. Laravel asks the Gate facade;
// here the gate is passed first, typed over the vec of arguments the rule
// passes: the model, the other arguments and the value, with PHP-falsy
// entries dropped as Laravel's array_filter does.
final class Can implements RuleContract, ValidatorAwareRule {
    // The current validator instance.
    protected ?Validator $validator = null;

    // Create a new rule over the gate, the ability to check and the
    // arguments to pass to the authorization check.
    public function __construct(
        protected Gate<vec<mixed>> $gate,
        protected string $ability,
        protected vec<mixed> $arguments = vec[],
    ) {}

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        return $this->gate->allows(
            $this->ability,
            Vec\filter(
                Vec\concat($this->arguments, vec[$value]),
                $argument ==> {
                    if ($argument is null || $argument === false) return false;
                    if ($argument is int) return $argument !== 0;
                    if ($argument is float) return $argument !== 0.0;
                    if ($argument is string)
                        return $argument !== '' && $argument !== '0';
                    if ($argument is Container<_>)
                        return !\HH\Lib\C\is_empty($argument);
                    return true;
                },
            ),
        );
    }

    // Get the validation error message.
    public function message(): RuleMessage {
        $message = $this->validator?->getTranslator()?->get('validation.can');

        if ($message is string && $message !== 'validation.can')
            return $message;
        if ($message is vec<_> || $message is dict<_, _>) {
            $messages = vec[];
            foreach ($message as $line) {
                if ($line is string) $messages[] = $line;
            }
            return $messages;
        }
        return vec['The :attribute field contains an unauthorized value.'];
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }
}
