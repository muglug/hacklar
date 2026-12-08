namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Validation\{
    Rule,
    RuleMessage,
    ValidatorAwareRule,
};
use type Illuminate\Validation\Validator;

// Enum cases: one, or a list or other Traversable (such as a Collection).
case type EnumCases<T as arraykey> = T | Traversable<T>;

// Laravel's Illuminate\Validation\Rules\Enum, made by Rule::enum(). Hack
// enums are not objects: a case is its backing value, and the type is the
// enum's classname (Status::class). A value passes when the enum's coerce()
// accepts it, so a numeric string such as "1" passes for an int enum, as
// PHP's tryFrom() does. Hack has no unbacked (pure) enums.
final class Enum<T as arraykey>
    implements Rule, ValidatorAwareRule, \HackCompat\Validation\StringableRule {
    use \Illuminate\Support\Traits\Conditionable;

    // The current validator instance.
    protected ?Validator $validator = null;

    // The cases that should be considered valid.
    protected vec<T> $only = vec[];

    // The cases that should be considered invalid.
    protected vec<T> $except = vec[];

    // Create a new rule instance.
    public function __construct(protected \HH\enumname<T> $type) {}

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        if (!($value is arraykey)) {
            return false;
        }

        $type = \HH\classname_to_class($this->type);
        $case = $type::coerce($value);

        /* HAKANA_IGNORE[MixedAnyArgument] coerce() returns the enum's T. */
        return $case is nonnull && $this->isDesirable($case);
    }

    // Specify the cases that should be considered valid.
    public function only(EnumCases<T> $values): this {
        $this->only = self::wrap($values);

        return $this;
    }

    // Specify the cases that should be considered invalid.
    public function except(EnumCases<T> $values): this {
        $this->except = self::wrap($values);

        return $this;
    }

    private static function wrap(EnumCases<T> $values): vec<T> {
        return $values is Traversable<_> ? vec($values) : vec[$values];
    }

    // Determine if the given case is a valid case based on the only /
    // except values.
    protected function isDesirable(T $value): bool {
        if (!C\is_empty($this->only)) {
            return C\contains($this->only, $value);
        }
        if (!C\is_empty($this->except)) {
            return !C\contains($this->except, $value);
        }

        return true;
    }

    // Get the validation error message.
    public function message(): RuleMessage {
        $message = $this->validator?->getTranslator()?->get('validation.enum');

        if ($message is string && $message !== 'validation.enum') {
            return $message;
        }
        if ($message is vec<_>) {
            return Vec\map($message, $line ==> (string)$line);
        }

        return vec['The selected :attribute is invalid.'];
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        $type = \HH\classname_to_class($this->type);
        $cases = !C\is_empty($this->only)
            ? $this->only
            : Vec\filter(
                vec($type::getValues()),
                /* HAKANA_IGNORE[MixedAnyArgument] getValues() holds the enum's T. */
                $case ==> !C\contains($this->except, $case),
            );

        return 'in:'.
            Str\join(
                Vec\map(
                    $cases,
                    $case ==> '"'.Str\replace((string)$case, '"', '""').'"',
                ),
                ',',
            );
    }
}
