namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Validation\{
    DataAwareRule,
    Rule,
    ValidatorAwareRule,
};
use type Illuminate\Validation\{RuleSet, Validator};

// The default email rule: an instance, or a callback that makes one.
case type EmailDefault = Email | (function(): Email);

// Laravel's Illuminate\Validation\Rules\Email, made by Rule::email(). It
// validates the attribute with a fresh Validator running the "email:..."
// rule it builds, plus any custom rules. Laravel resolves that validator
// through the Validator facade; here it is built directly with the
// current validator's translator, messages and attribute names. defaults()
// returns null when it sets the default (Laravel returns void). Macros
// are not ported.
final class Email implements Rule, DataAwareRule, ValidatorAwareRule {
    use \Illuminate\Support\Traits\Conditionable;

    public bool $validateMxRecord = false;
    public bool $preventSpoofing = false;
    public bool $nativeValidation = false;
    public bool $nativeValidationWithUnicodeAllowed = false;
    public bool $rfcCompliant = false;
    public bool $strictRfcCompliant = false;

    // The validator performing the validation.
    protected ?Validator $validator = null;

    // The data under validation.
    protected dict<arraykey, mixed> $data = dict[];

    // Custom rules merged into the validation rules.
    protected vec<\Hacklar\Rule> $customRules = vec[];

    // The error messages after validation, if any.
    protected vec<string> $messages = vec[];

    // The callback (or instance) giving the "default" email rule.
    public static ?EmailDefault $defaultCallback = null;

    // Set the default callback for the email rule, or get the default
    // email rule when no callback is given.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the default only when getting it. */
    public static function defaults(?EmailDefault $callback = null): ?Email {
        if ($callback is null) {
            return self::default();
        }

        self::$defaultCallback = $callback;
        return null;
    }

    // Get the default configuration of the email rule.
    public static function default(): Email {
        $callback = self::$defaultCallback;
        if ($callback is null) return new Email();
        return $callback is Email ? $callback : $callback();
    }

    // Ensure that the email is an RFC compliant email address.
    public function rfcCompliant(bool $strict = false): this {
        if ($strict) {
            $this->strictRfcCompliant = true;
        } else {
            $this->rfcCompliant = true;
        }

        return $this;
    }

    // Ensure that the email is a strictly enforced RFC compliant email
    // address.
    public function strict(): this {
        return $this->rfcCompliant(true);
    }

    // Ensure that the email address has a valid MX record.
    public function validateMxRecord(): this {
        $this->validateMxRecord = true;

        return $this;
    }

    // Ensure that the email address is not attempting to spoof another
    // email address using invalid unicode characters.
    public function preventSpoofing(): this {
        $this->preventSpoofing = true;

        return $this;
    }

    // Ensure the email address is valid using PHP's native email
    // validation functions.
    public function withNativeValidation(bool $allowUnicode = false): this {
        if ($allowUnicode) {
            $this->nativeValidationWithUnicodeAllowed = true;
        } else {
            $this->nativeValidation = true;
        }

        return $this;
    }

    // Specify additional validation rules that should be merged with the
    // default rules during validation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function rules(RuleSet $rules): this {
        $this->customRules = Vec\concat(
            $this->customRules,
            $rules is vec<_> ? $rules : vec[$rules],
        );

        return $this;
    }

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        $this->messages = vec[];

        $validator = new Validator(
            $this->validator?->getTranslator(),
            $this->data,
            dict[$attribute => $this->buildValidationRules()],
            $this->validator?->customMessages ?? dict[],
            $this->validator?->customAttributes ?? dict[],
        );

        if ($validator->fails()) {
            $this->messages =
                Vec\concat($this->messages, $validator->messages()->all());

            return false;
        }

        return true;
    }

    // Build the list of underlying validation rules from the current state.
    protected function buildValidationRules(): vec<\Hacklar\Rule> {
        $rules = vec[];

        if ($this->rfcCompliant) {
            $rules[] = 'rfc';
        }

        if ($this->strictRfcCompliant) {
            $rules[] = 'strict';
        }

        if ($this->validateMxRecord) {
            $rules[] = 'dns';
        }

        if ($this->preventSpoofing) {
            $rules[] = 'spoof';
        }

        if ($this->nativeValidation) {
            $rules[] = 'filter';
        }

        if ($this->nativeValidationWithUnicodeAllowed) {
            $rules[] = 'filter_unicode';
        }

        $email = C\is_empty($rules) ? 'email' : 'email:'.Str\join($rules, ',');

        return Vec\concat(vec[$email], $this->customRules);
    }

    // Get the validation error messages.
    public function message(): vec<string> {
        return $this->messages;
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }

    // Set the current data under validation.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function setData(dict<arraykey, mixed> $data): this {
        $this->data = $data;

        return $this;
    }
}
