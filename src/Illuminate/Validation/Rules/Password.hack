namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Contracts\Validation\{
    DataAwareRule,
    ImplicitRule,
    RuleMessage,
    UncompromisedVerifier,
    ValidatorAwareRule,
};
use type Illuminate\Http\Client\Factory as HttpFactory;
use type Illuminate\Support\Arr;
use type Illuminate\Validation\{NotPwnedVerifier, RuleSet, Validator};

// A callback giving the "default" password rule.
type PasswordDefaultCallback = (function(): ?Password);
// The default password rule, or the callback that makes it.
case type PasswordDefaults = Password | PasswordDefaultCallback;

// The state of a password rule, from appliedRules().
type PasswordAppliedRules = shape(
    'min' => int,
    'max' => ?int,
    'mixedCase' => bool,
    'letters' => bool,
    'numbers' => bool,
    'symbols' => bool,
    'uncompromised' => bool,
    'compromisedThreshold' => int,
    'customRules' => vec<\Hacklar\Rule>,
);

/**
 * Laravel's Illuminate\Validation\Rules\Password. It validates by running a
 * nested Validator over its rule list (required/sometimes, string, min, max
 * and the custom rules) plus after-callback checks for mixed case, letters,
 * symbols and numbers, and collects that validator's messages.
 *
 * Hack differences: defaults() takes a Password or a callback returning
 * one (Hack's types reject anything else, where Laravel throws), and
 * always sets; read the default with default(). Laravel resolves the
 * UncompromisedVerifier from the container: here it is the one given to
 * setUncompromisedVerifier(), or a NotPwnedVerifier over a new HTTP client
 * factory, as Laravel's ValidationServiceProvider binds. Laravel's
 * instance call `$password->min(8)` (a static method returning a new rule)
 * is Password::min(8).
 */
final class Password
    implements
        DataAwareRule,
        ImplicitRule,
        \IteratorAggregate<\Hacklar\Rule>,
        ValidatorAwareRule {
    use \Illuminate\Support\Traits\Conditionable;

    // The validator performing the validation.
    protected ?Validator $validator = null;

    // The data under validation.
    protected ?dict<arraykey, mixed> $data = null;

    // The minimum size of the password.
    protected int $min = 8;

    // The maximum size of the password.
    protected ?int $max = null;

    // If the password is required.
    protected bool $required = false;

    // If the password should only be validated when present.
    protected bool $sometimes = false;

    // If the password requires at least one uppercase and one lowercase
    // letter.
    protected bool $mixedCase = false;

    // If the password requires at least one letter.
    protected bool $letters = false;

    // If the password requires at least one number.
    protected bool $numbers = false;

    // If the password requires at least one symbol.
    protected bool $symbols = false;

    // If the password should not have been compromised in data leaks.
    protected bool $uncompromised = false;

    // The number of times a password can appear in data leaks before being
    // considered compromised.
    protected int $compromisedThreshold = 0;

    // Additional validation rules that should be merged into the default
    // rules during validation.
    protected vec<\Hacklar\Rule> $customRules = vec[];

    // The failure messages, if any.
    protected vec<string> $messages = vec[];

    // The callback that will generate the "default" version of the
    // password rule.
    public static ?PasswordDefaults $defaultCallback = null;

    // The verifier uncompromised() uses, in place of Laravel's container
    // binding; null uses a NotPwnedVerifier.
    public static ?UncompromisedVerifier $uncompromisedVerifier = null;

    // Create a new rule instance.
    public function __construct(int $min) {
        $this->min = $min < 1 ? 1 : $min;
    }

    // Set the default callback to be used for determining a password's
    // default rules.
    public static function defaults(PasswordDefaults $callback): void {
        self::$defaultCallback = $callback;
    }

    // Get the default configuration of the password rule.
    public static function default(): Password {
        $callback = self::$defaultCallback;
        $password = $callback is Password || $callback is null
            ? $callback
            : $callback();

        return $password ?? self::min(8);
    }

    // Get the default configuration of the password rule and mark the
    // field as required.
    public static function required(): Password {
        $password = self::default();

        $password->required = true;

        return $password;
    }

    // Get the default configuration of the password rule and mark the
    // field as sometimes being required.
    public static function sometimes(): Password {
        $password = self::default();

        $password->sometimes = true;

        return $password;
    }

    // Set the verifier uncompromised() checks passwords with (Hack's
    // stand-in for Laravel's container binding); null restores the
    // NotPwnedVerifier.
    public static function setUncompromisedVerifier(
        ?UncompromisedVerifier $verifier,
    ): void {
        self::$uncompromisedVerifier = $verifier;
    }

    // Set the performing validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }

    // Set the data under validation.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function setData(dict<arraykey, mixed> $data): this {
        $this->data = $data;

        return $this;
    }

    // Set the minimum size of the password.
    public static function min(int $size): Password {
        return new Password($size);
    }

    // Set the maximum size of the password.
    public function max(int $size): this {
        $this->max = $size;

        return $this;
    }

    // Ensures the password has not been compromised in data leaks.
    public function uncompromised(int $threshold = 0): this {
        $this->uncompromised = true;

        $this->compromisedThreshold = $threshold;

        return $this;
    }

    // Makes the password require at least one uppercase and one lowercase
    // letter.
    public function mixedCase(): this {
        $this->mixedCase = true;

        return $this;
    }

    // Makes the password require at least one letter.
    public function letters(): this {
        $this->letters = true;

        return $this;
    }

    // Makes the password require at least one number.
    public function numbers(): this {
        $this->numbers = true;

        return $this;
    }

    // Makes the password require at least one symbol.
    public function symbols(): this {
        $this->symbols = true;

        return $this;
    }

    // Specify additional validation rules that should be merged with the
    // default rules during validation.
    public function rules(RuleSet $rules): this {
        $this->customRules = $rules is vec<_> ? $rules : vec[$rules];

        return $this;
    }

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        $this->messages = vec[];
        $data = $this->data ?? dict[];

        // An attribute whose data keys hold dots arrives with them escaped
        // (Laravel's placeholders), which the validator resolves.
        if (
            !$this->required &&
            !$this->sometimes &&
            !Arr::has($data, $attribute) &&
            !(
                Str\contains($attribute, '\\.') &&
                $this->validator?->getValue($attribute) is nonnull
            )
        )
            return true;

        if (
            self::blank($value) &&
            !$this->required &&
            ($this->validator?->hasRule($attribute, vec['Nullable']) ?? false)
        ) {
            return true;
        }

        $parent = $this->validator;
        $validator = (
            new Validator(
                $parent?->getTranslator(),
                $data,
                dict[$attribute => $this->ruleList()],
                $parent?->customMessages ?? dict[],
                $parent?->customAttributes ?? dict[],
            )
        )->after((Validator $validator) ==> {
            if (!($value is string)) return;

            if (
                $this->mixedCase &&
                !Regex\matches(
                    $value,
                    re"/(\p{Ll}+.*\p{Lu})|(\p{Lu}+.*\p{Ll})/u",
                )
            ) {
                $validator->addFailure($attribute, 'password.mixed');
            }

            if ($this->letters && !Regex\matches($value, re"/\pL/u")) {
                $validator->addFailure($attribute, 'password.letters');
            }

            if (
                $this->symbols &&
                !Regex\matches($value, re"/\p{Z}|\p{S}|\p{P}/u")
            ) {
                $validator->addFailure($attribute, 'password.symbols');
            }

            if ($this->numbers && !Regex\matches($value, re"/\pN/u")) {
                $validator->addFailure($attribute, 'password.numbers');
            }
        });

        if ($validator->fails()) {
            return $this->fail($validator->messages()->all());
        }

        if (
            $this->uncompromised &&
            !(
                self::$uncompromisedVerifier ??
                new NotPwnedVerifier(new HttpFactory())
            )->verify(shape(
                'value' => $value,
                'threshold' => $this->compromisedThreshold,
            ))
        ) {
            $validator->addFailure($attribute, 'password.uncompromised');

            return $this->fail($validator->messages()->all());
        }

        return true;
    }

    // Get the validation error message.
    public function message(): RuleMessage {
        return $this->messages;
    }

    // Adds the given failures, and return false.
    protected function fail(vec<string> $messages): bool {
        $this->messages = Vec\concat($this->messages, $messages);

        return false;
    }

    // Get information about the current state of the password validation
    // rules.
    public function appliedRules(): PasswordAppliedRules {
        return shape(
            'min' => $this->min,
            'max' => $this->max,
            'mixedCase' => $this->mixedCase,
            'letters' => $this->letters,
            'numbers' => $this->numbers,
            'symbols' => $this->symbols,
            'uncompromised' => $this->uncompromised,
            'compromisedThreshold' => $this->compromisedThreshold,
            'customRules' => $this->customRules,
        );
    }

    // Convert the password rule to a passwordrules HTML attribute string.
    // See https://developer.apple.com/password-rules/.
    public function toPasswordRulesString(): string {
        $rules = vec['minlength: '.$this->min];

        $max = $this->max;
        if ($max is nonnull && $max !== 0) {
            $rules[] = 'maxlength: '.$max;
        }

        if ($this->mixedCase) {
            $rules[] = 'required: lower';
            $rules[] = 'required: upper';
        } else if ($this->letters) {
            $rules[] = 'required: lower';
        }

        if ($this->numbers) {
            $rules[] = 'required: digit';
        }

        if ($this->symbols) {
            $rules[] = 'required: special';
        }

        return Str\join($rules, '; ').';';
    }

    // Get an iterator for the password validation rules.
    public function getIterator(): \HH\Iterator<\Hacklar\Rule> {
        foreach ($this->ruleList() as $rule) {
            yield $rule;
        }
    }

    // The password validation rules, which Laravel spreads from the
    // iterator.
    private function ruleList(): vec<\Hacklar\Rule> {
        $max = $this->max;
        return Vec\concat(
            $this->required ? vec['required'] : vec[],
            $this->sometimes ? vec['sometimes'] : vec[],
            vec['string', 'min:'.$this->min],
            $max is nonnull && $max !== 0 ? vec['max:'.$max] : vec[],
            $this->customRules,
        );
    }

    // Laravel's blank(): null, a whitespace-only string or an empty
    // container.
    private static function blank(mixed $value): bool {
        if ($value is null) return true;
        if ($value is string) return Str\trim($value) === '';
        if ($value is Container<_>) return C\is_empty($value);
        return false;
    }
}
