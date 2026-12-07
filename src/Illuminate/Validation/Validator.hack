namespace Illuminate\Validation;

use namespace HH\Lib\{C, Dict, Keyset, Regex, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Support\ValidatedInput;
use type Hacklar\{DataPath, PrecognitiveFields, ValidationSelection};

type AfterValidationCallback = (function(Validator): void);
type ValidatorExtension = (function(
    string,
    mixed,
    vec<string>,
    Validator,
): bool);
type ValidatorReplacer = (function(
    string,
    string,
    string,
    vec<string>,
    Validator,
): string);
case type RuleNames = string | vec<string>;
case type AfterValidationCallbacks = AfterValidationCallback
    | vec<AfterValidationCallback>;

type ValidationExceptionFactory = (function(Validator): ValidationException);

final class Validator {
    private ?ValidationExceptionFactory $exception = null;
    use Concerns\FormatsMessages, Concerns\ValidatesAttributes;

    private dict<string, vec<string>> $errors = dict[];
    // Laravel rules by concrete attribute, for hasRule() and getRule().
    private dict<string, vec<\HackCompat\Validation\Check>> $rules = dict[];
    private dict<string, vec<\HackCompat\Validation\Check>> $fieldRules =
        dict[];
    // Rules from setRules() and addRules(), checked on each run.
    private vec<(string, vec<\Hacklar\Rule>)> $declaredRules = vec[];
    private dict<string, dict<string, vec<string>>> $failedRules = dict[];
    private dict<string, dict<string, vec<string>>> $fieldFailedRules = dict[];
    private keyset<string> $excludeAttributes = keyset[];
    private keyset<string> $fieldExcludeAttributes = keyset[];
    public dict<string, ValidatorExtension> $extensions = dict[];

    private vec<string> $implicitRules = vec[
        'Accepted',
        'AcceptedIf',
        'Declined',
        'DeclinedIf',
        'Filled',
        'Missing',
        'MissingIf',
        'MissingUnless',
        'MissingWith',
        'MissingWithAll',
        'Present',
        'PresentIf',
        'PresentUnless',
        'PresentWith',
        'PresentWithAll',
        'Required',
        'RequiredIf',
        'RequiredIfAccepted',
        'RequiredIfDeclined',
        'RequiredUnless',
        'RequiredWith',
        'RequiredWithAll',
        'RequiredWithout',
        'RequiredWithoutAll',
    ];
    private vec<string> $dependentRules = vec[
        'After',
        'AfterOrEqual',
        'Before',
        'BeforeOrEqual',
        'Confirmed',
        'Different',
        'ExcludeIf',
        'ExcludeUnless',
        'ExcludeWith',
        'ExcludeWithout',
        'Gt',
        'Gte',
        'Lt',
        'Lte',
        'AcceptedIf',
        'DeclinedIf',
        'RequiredIf',
        'RequiredIfAccepted',
        'RequiredIfDeclined',
        'RequiredUnless',
        'RequiredWith',
        'RequiredWithAll',
        'RequiredWithout',
        'RequiredWithoutAll',
        'PresentIf',
        'PresentUnless',
        'PresentWith',
        'PresentWithAll',
        'Prohibited',
        'ProhibitedIf',
        'ProhibitedIfAccepted',
        'ProhibitedIfDeclined',
        'ProhibitedUnless',
        'Prohibits',
        'MissingIf',
        'MissingUnless',
        'MissingWith',
        'MissingWithAll',
        'Same',
        'Unique',
    ];
    private vec<string> $excludeRules = vec[
        'Exclude',
        'ExcludeIf',
        'ExcludeUnless',
        'ExcludeWith',
        'ExcludeWithout',
    ];
    private vec<string> $defaultNumericRules =
        vec['Numeric', 'Integer', 'Decimal'];
    private vec<AfterValidationCallback> $afterCallbacks = vec[];
    private ?Ref<dict<string, vec<string>>> $activeErrors = null;
    private ?dict<string, vec<string>> $checkedErrors = null;
    private ValidationSelection $selection;
    private bool $stopOnFirstFailure = false;

    public function __construct(
        private dict<arraykey, mixed> $input,
        private ?PrecognitiveFields $precognitiveFields = null,
    ) {
        $this->selection = new ValidationSelection();
    }

    public function getData(): dict<arraykey, mixed> {
        return $this->input;
    }

    public function after(AfterValidationCallbacks $callback): this {
        foreach (
            $callback is vec<_> ? $callback : vec[$callback] as $registered
        ) {
            $this->afterCallbacks[] = $registered;
            $this->checkedErrors = null;
        }
        return $this;
    }

    public function passes(): bool {
        return C\is_empty(
            $this->activeErrors?->value ?? $this->runAfterCallbacks(),
        );
    }

    public function fails(): bool {
        return !$this->passes();
    }

    public function errors(): dict<string, vec<string>> {
        return $this->activeErrors?->value ??
            $this->checkedErrors ??
            $this->runAfterCallbacks();
    }

    public function stopOnFirstFailure(bool $stopOnFirstFailure = true): this {
        $this->stopOnFirstFailure = $stopOnFirstFailure;
        return $this;
    }

    public static function bail(): \Hacklar\Rule {
        return
            new \Hacklar\ValidationRule($_value ==> null, false, false, true);
    }

    public static function text(int $max): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is string && \mb_strlen($v, 'UTF-8') <= $max
                ? null
                : 'Enter text of at most '.(string)$max.' characters.',
        );
    }
    public static function email(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is string &&
                \filter_var($v, \FILTER_VALIDATE_EMAIL) !== false
                ? null
                : 'Enter a valid email address.',
        );
    }
    public static function positiveInteger(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==>
                \filter_var($v, \FILTER_VALIDATE_INT) !== false && (int)$v > 0
                    ? null
                    : 'Enter a positive integer.',
        );
    }
    public static function required(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is null ||
                ($v is string && Str\trim($v) === '') ||
                (($v is vec<_> || $v is dict<_, _>) && C\is_empty($v))
                ? 'This field is required.'
                : null,
            true,
        );
    }
    public static function nullable(\Hacklar\Rule $rule): \Hacklar\Rule {
        invariant(
            !($rule is \HackCompat\Validation\Check),
            'Combine Laravel rules with Rules::nullable() instead',
        );
        return new \Hacklar\ValidationRule(
            $v ==> $v is null
                ? null
                : (
                    $rule is \Hacklar\ValidationRule
                        ? ($rule->validate)($v)
                        : $rule($v)
                ),
            false,
            true,
        );
    }
    public static function oneOf(keyset<arraykey> $allowed): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> ($v is string || $v is num || $v is bool) &&
                C\any($allowed, $a ==> (string)$a === (string)$v)
                ? null
                : 'Select a supported value.',
        );
    }
    public static function number(num $min, num $max): \Hacklar\Rule {
        invariant($min <= $max, 'Invalid numeric range');
        return new \Hacklar\ValidationRule(
            $v ==> ($v is num || $v is string) &&
                \is_numeric($v) &&
                (float)$v >= $min &&
                (float)$v <= $max
                ? null
                : 'Enter a number in the allowed range.',
        );
    }
    public static function listOf(int $min, int $max): \Hacklar\Rule {
        invariant($min >= 0 && $min <= $max, 'Invalid list size');
        return new \Hacklar\ValidationRule(
            $v ==> $v is vec<_> && C\count($v) >= $min && C\count($v) <= $max
                ? null
                : 'Provide a list of the allowed size.',
        );
    }
    public static function distinct(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule($v ==> {
            if (!($v is vec<_>)) return 'Expected a list.';
            $seen = vec[];
            foreach ($v as $item) {
                if (C\any($seen, $old ==> \HH\Lib\Legacy_FIXME\eq($old, $item)))
                    return 'List values must be distinct.';
                $seen[] = $item;
            }
            return null;
        });
    }
    public static function pattern(
        \HH\Lib\Regex\Pattern<\HH\Lib\Regex\Match> $pattern,
    ): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is string && \HH\Lib\Regex\matches($v, $pattern)
                ? null
                : 'The format is invalid.',
        );
    }
    public static function accepted(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v === true ||
                $v === 1 ||
                (
                    $v is string &&
                    C\contains(keyset['yes', 'on', '1', 'true'], $v)
                )
                ? null
                : 'This field must be accepted.',
            true,
        );
    }
    public static function date(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule($v ==> {
            if ($v is \DateTimeInterface) return null;
            if (!($v is string || $v is num)) return 'Enter a valid date.';
            try {
                if (\strtotime((string)$v) === false)
                    return 'Enter a valid date.';
            } catch (\Exception $_) {
                return 'Enter a valid date.';
            }
            $parts = self::parseDate((string)$v) as dict<_, _>;
            return \checkdate(
                (int)($parts['month'] ?? 0),
                (int)($parts['day'] ?? 0),
                (int)($parts['year'] ?? 0),
            )
                ? null
                : 'Enter a valid calendar date.';
        });
    }
    private static function parseDate(string $value): mixed {
        return \date_parse($value);
    }
    public function same(string $field, string $other): void {
        if (
            $this->shouldStop() ||
            !$this->validatesAttribute(Str\replace($field, '.', '\\.'))
        ) return;
        if (
            !C\contains_key($this->input, $field) ||
            !C\contains_key($this->input, $other) ||
            $this->input[$field] !== $this->input[$other]
        )
            $this->add($field, 'The two fields must match.');
    }
    public function sometimes(
        string $field,
        (function(dict<arraykey, mixed>): bool) $when,
        vec<\Hacklar\Rule> $rules,
    ): void {
        if ($when($this->input)) $this->field($field, $rules);
    }
    public function field(string $path, vec<\Hacklar\Rule> $rules): void {
        $this->checkedErrors = null;
        $segments = self::validationSegments($path);
        $this->walk(
            $this->input,
            $segments,
            0,
            vec[],
            $rules,
            true,
            $path,
            true,
        );
        $this->fieldRules = $this->rules;
        $this->walk(
            $this->input,
            $segments,
            0,
            vec[],
            $rules,
            true,
            $path,
            false,
        );
    }

    private static function validationSegments(string $path): vec<string> {
        $segments = vec[];
        $part = '';
        $length = Str\length($path);
        for ($i = 0; $i < $length; $i++) {
            $character = $path[$i];
            if ($character === '\\' && ($path[$i + 1] ?? '') === '.') {
                $part .= '.';
                $i++;
            } else if ($character === '.') {
                $segments[] = $part;
                $part = '';
            } else {
                $part .= $character;
            }
        }
        $segments[] = $part;
        return $segments;
    }

    private function validatesAttribute(string $attribute): bool {
        $fields = $this->precognitiveFields;
        return $fields is null || $fields->includes($attribute);
    }

    private function walk(
        mixed $node,
        vec<string> $path,
        int $i,
        vec<arraykey> $concrete,
        vec<\Hacklar\Rule> $rules,
        bool $present,
        string $pattern,
        bool $register,
    ): void {
        if (!$register && $this->shouldStop()) return;

        if ($i === C\count($path)) {
            $name = Str\join(Vec\map($concrete, $key ==> (string)$key), '.');
            if ($register) {
                $this->registerRules($name, $pattern, $rules);
                return;
            }
            $fields = $this->precognitiveFields;
            if ($fields is nonnull) {
                $attribute = Str\join(
                    Vec\map(
                        $concrete,
                        $part ==> Str\replace((string)$part, '.', '\\.'),
                    ),
                    '.',
                );
                if (!$fields->includes($attribute)) return;
            }

            $selection = $this->declare($concrete);
            $selection->selected = false;
            $nullable = C\any(
                $rules,
                $rule ==> $rule is \Hacklar\ValidationRule && $rule->nullable,
            ) ||
                $this->hasRule($name, 'Nullable');
            $bail = C\any(
                $rules,
                $rule ==> $rule is \Hacklar\ValidationRule && $rule->bail,
            ) ||
                $this->hasRule($name, 'Bail');
            foreach ($rules as $rule) {
                if ($this->shouldBeExcluded($name)) break;
                if ($rule is \HackCompat\Validation\Check) {
                    $this->validateAttribute($name, $rule, $node);
                    if (
                        $this->shouldBeExcluded($name) ||
                        $this->shouldStopValidating($name)
                    ) break;
                    continue;
                }
                $implicit = $rule is \Hacklar\ValidationRule && $rule->implicit;
                if (
                    !$implicit &&
                    (
                        !$present ||
                        ($node is string && Str\trim($node) === '') ||
                        ($nullable && $node is null)
                    )
                ) continue;
                $error = $rule is \Hacklar\ValidationRule
                    ? ($rule->validate)($node)
                    : $rule($node);
                if ($error is nonnull) {
                    $this->add($name, $error);
                    if ($bail || $implicit) break;
                }
            }
            $selection->selected = $present && !$this->shouldBeExcluded($name);
            return;
        }

        $segment = $path[$i];
        $container = $node is vec<_> || $node is dict<_, _> ? $node : null;
        if ($segment === '*') {
            if ($container is null) return;
            foreach ($container as $index => $item) {
                $this->walk(
                    $item,
                    $path,
                    $i + 1,
                    Vec\concat($concrete, vec[$index]),
                    $rules,
                    true,
                    $pattern,
                    $register,
                );
                if (!$register && $this->shouldStop()) break;
            }
            return;
        }

        $key =
            $container is null ? $segment : DataPath::key($container, $segment);
        $exists = $container is nonnull && C\contains_key($container, $key);
        $this->walk(
            $exists ? \HH\idx($container, $key) : null,
            $path,
            $i + 1,
            Vec\concat($concrete, vec[$key]),
            $rules,
            $exists,
            $pattern,
            $register,
        );
    }

    private function declare(vec<arraykey> $path): ValidationSelection {
        $selection = $this->selection;
        foreach ($path as $key) {
            $child = $selection->children[$key] ?? new ValidationSelection();
            $selection->children[$key] = $child;
            $selection = $child;
        }
        return $selection;
    }

    public function validated(): dict<arraykey, mixed> {
        $this->check();
        return self::project($this->input, $this->selection);
    }

    public function safe(): ValidatedInput {
        return new ValidatedInput($this->validated());
    }

    private static function project(
        KeyedContainer<arraykey, mixed> $input,
        ValidationSelection $selection,
    ): dict<arraykey, mixed> {
        $result = dict[];
        foreach ($input as $key => $value) {
            $field = $selection->children[$key] ?? null;
            if ($field is null) continue;
            if (
                ($value is vec<_> || $value is dict<_, _>) &&
                !C\is_empty($field->children)
            ) {
                $children = self::project($value, $field);
                if (!C\is_empty($children)) {
                    $result[$key] =
                        $value is vec<_> && \HH\is_list_like($children)
                            ? vec($children)
                            : $children;
                }
            } else if ($field->selected) {
                $result[$key] = $value;
            }
        }
        return $result;
    }

    public function add(string $field, string $message): void {
        $active = $this->activeErrors;
        if ($active is nonnull) {
            $messages = $active->value[$field] ?? vec[];
            if (!C\contains($messages, $message)) {
                $messages[] = $message;
                $active->value[$field] = $messages;
            }
            return;
        }

        // A MessageBag keeps each message once per key.
        $messages = $this->errors[$field] ?? vec[];
        if (C\contains($messages, $message)) return;
        $messages[] = $message;
        $this->errors[$field] = $messages;
        $this->checkedErrors = null;
    }
    /**
     * Laravel's exists rule. Rules here are synchronous, so the database
     * checks are async methods the caller awaits; table and column names
     * come from the application and values are parameterized. A list value
     * passes when every distinct item exists.
     */
    public async function validateExists(
        \Hacklar\Executor $db,
        string $table,
        string $column,
        mixed $value,
    ): Awaitable<bool> {
        if ($value is vec<_>) {
            $values = vec[];
            foreach ($value as $item) {
                if (!($item is null || $item is arraykey || $item is float))
                    return false;
                $values[] = $item;
            }
            $distinct = \HH\Lib\Vec\unique_by($values, $v ==> (string)$v);
            if (C\is_empty($distinct)) return true;
            return
                await $this->getExistCount($db, $table, $column, $distinct) >=
                    C\count($distinct);
        }
        if (!($value is null || $value is arraykey || $value is float))
            return false;
        return
            await $this->getExistCount($db, $table, $column, vec[$value]) > 0;
    }

    protected async function getExistCount(
        \Hacklar\Executor $db,
        string $table,
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): Awaitable<int> {
        $result = await $db->execute(
            \Hacklar\Sql::raw('SELECT COUNT(DISTINCT ')
                ->then(\Hacklar\Sql::identifier($column))
                ->then(\Hacklar\Sql::raw(') AS aggregate FROM '))
                ->then(\Hacklar\Sql::identifier($table))
                ->then(\Hacklar\Sql::raw(' WHERE '))
                ->then(\Hacklar\Sql::inList($column, $values)),
        );
        return (int)($result['rows'][0]['aggregate'] ?? 0);
    }

    // Laravel's unique rule, optionally ignoring the row whose $idColumn
    // is $ignore.
    public async function validateUnique(
        \Hacklar\Executor $db,
        string $table,
        string $column,
        \HackCompat\Scalar $value,
        ?\HackCompat\Scalar $ignore = null,
        string $idColumn = 'id',
    ): Awaitable<bool> {
        $query = \Hacklar\Sql::raw('SELECT COUNT(*) AS aggregate FROM ')
            ->then(\Hacklar\Sql::identifier($table))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then(
                \Hacklar\Sql::compare($column, \Hacklar\Comparison::EQ, $value),
            );
        if ($ignore is nonnull)
            $query = $query->then(\Hacklar\Sql::raw(' AND '))
                ->then(
                    \Hacklar\Sql::compare(
                        $idColumn,
                        \Hacklar\Comparison::NE,
                        $ignore,
                    ),
                );
        $result = await $db->execute($query);
        return (int)($result['rows'][0]['aggregate'] ?? 0) === 0;
    }

    // Pass application-defined table and column names. Values are parameterized.
    public async function presence(
        \Hacklar\Executor $db,
        string $field,
        string $table,
        string $column,
        \HackCompat\Scalar $value,
        bool $mustExist,
    ): Awaitable<void> {
        if ($this->shouldStop() || !$this->validatesAttribute($field)) return;
        $result = await $db->execute(
            \Hacklar\Sql::raw('SELECT 1 AS present FROM ')
                ->then(\Hacklar\Sql::identifier($table))
                ->then(\Hacklar\Sql::raw(' WHERE '))
                ->then(
                    \Hacklar\Sql::compare(
                        $column,
                        \Hacklar\Comparison::EQ,
                        $value,
                    ),
                )
                ->then(\Hacklar\Sql::raw(' LIMIT 1')),
        );
        if ($mustExist === C\is_empty($result['rows'])) {
            $this->add(
                $field,
                $mustExist
                    ? 'The selected value does not exist.'
                    : 'This value is already in use.',
            );
        }
    }
    private function shouldStop(): bool {
        return $this->stopOnFirstFailure &&
            !C\is_empty($this->activeErrors?->value ?? $this->errors);
    }

    private function runAfterCallbacks(): dict<string, vec<string>> {
        // Eager rule errors persist across runs. Callback errors belong to this run.
        $active = new Ref($this->errors);
        $this->activeErrors = $active;
        $this->checkedErrors = null;
        $this->failedRules = $this->fieldFailedRules;
        $this->excludeAttributes = $this->fieldExcludeAttributes;
        $this->distinctValues = dict[];
        $this->distinctValueGroups = dict[];
        try {
            foreach ($this->declaredRules as list($path, $rules)) {
                if ($this->shouldStop()) break;
                $this->walk(
                    $this->input,
                    self::validationSegments($path),
                    0,
                    vec[],
                    $rules,
                    true,
                    $path,
                    false,
                );
            }
            foreach ($this->afterCallbacks as $callback)
                $callback($this);
            $this->checkedErrors = $active->value;
            return $active->value;
        } finally {
            $this->activeErrors = null;
        }
    }

    public function check(): void {
        if (C\is_empty($this->errors())) return;
        $exception = $this->exception;
        throw $exception is null
            ? new \Illuminate\Validation\ValidationException($this)
            : $exception($this);
    }

    // Laravel takes a ValidationException subclass name; here a factory
    // builds the exception from the validator.
    public function getException(): ?ValidationExceptionFactory {
        return $this->exception;
    }

    public function setException(?ValidationExceptionFactory $exception): this {
        $this->exception = $exception;
        return $this;
    }

    public function makeReplacements(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        $message = $this->replaceAttributePlaceholder(
            $message,
            $this->getDisplayableAttribute($attribute),
        );
        $message = $this->replaceInputPlaceholder($message, $attribute);
        $message = $this->replaceIndexPlaceholder($message, $attribute);
        $message = $this->replacePositionPlaceholder($message, $attribute);
        $message =
            $this->replaceOrdinalPositionPlaceholder($message, $attribute);
        $lowerRule = self::snake($rule);
        if (C\contains_key($this->replacers, $lowerRule))
            return $this->callReplacer(
                $message,
                $attribute,
                $lowerRule,
                $parameters,
                $this,
            );
        return $this->replaceForRule($message, $attribute, $rule, $parameters);
    }

    // PHP Laravel calls "replace{$rule}" when it exists. Hack has no dynamic
    // method calls, so the rules with placeholders are listed here.
    private function replaceForRule(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        switch ($rule) {
            case 'AcceptedIf':
                return $this->replaceAcceptedIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DeclinedIf':
                return $this->replaceDeclinedIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Between':
                return $this->replaceBetween(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DateFormat':
                return $this->replaceDateFormat(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Decimal':
                return $this->replaceDecimal(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Different':
                return $this->replaceDifferent(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Digits':
                return $this->replaceDigits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DigitsBetween':
                return $this->replaceDigitsBetween(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Encoding':
                return $this->replaceEncoding(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Min':
                return
                    $this->replaceMin($message, $attribute, $rule, $parameters);
            case 'MinDigits':
                return $this->replaceMinDigits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Max':
                return
                    $this->replaceMax($message, $attribute, $rule, $parameters);
            case 'MaxDigits':
                return $this->replaceMaxDigits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingIf':
                return $this->replaceMissingIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingUnless':
                return $this->replaceMissingUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingWith':
                return $this->replaceMissingWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingWithAll':
                return $this->replaceMissingWithAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MultipleOf':
                return $this->replaceMultipleOf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'In':
                return
                    $this->replaceIn($message, $attribute, $rule, $parameters);
            case 'Mimes':
                return $this->replaceMimes(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Mimetypes':
                return $this->replaceMimetypes(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Extensions':
                return $this->replaceExtensions(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Dimensions':
                return $this->replaceDimensions(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'NotIn':
                return $this->replaceNotIn(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'InArray':
                return $this->replaceInArray(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'InArrayKeys':
                return $this->replaceInArrayKeys(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ArrayKeys':
                return $this->replaceArrayKeys(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredArrayKeys':
                return $this->replaceRequiredArrayKeys(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentIf':
                return $this->replacePresentIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentUnless':
                return $this->replacePresentUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentWith':
                return $this->replacePresentWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentWithAll':
                return $this->replacePresentWithAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWith':
                return $this->replaceRequiredWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWithAll':
                return $this->replaceRequiredWithAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWithout':
                return $this->replaceRequiredWithout(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWithoutAll':
                return $this->replaceRequiredWithoutAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Size':
                return $this->replaceSize(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Gt':
                return
                    $this->replaceGt($message, $attribute, $rule, $parameters);
            case 'Lt':
                return
                    $this->replaceLt($message, $attribute, $rule, $parameters);
            case 'Gte':
                return
                    $this->replaceGte($message, $attribute, $rule, $parameters);
            case 'Lte':
                return
                    $this->replaceLte($message, $attribute, $rule, $parameters);
            case 'RequiredIf':
                return $this->replaceRequiredIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredIfAccepted':
                return $this->replaceRequiredIfAccepted(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredIfDeclined':
                return $this->replaceRequiredIfDeclined(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredUnless':
                return $this->replaceRequiredUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedIf':
                return $this->replaceProhibitedIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedIfAccepted':
                return $this->replaceProhibitedIfAccepted(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedIfDeclined':
                return $this->replaceProhibitedIfDeclined(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedUnless':
                return $this->replaceProhibitedUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Prohibits':
                return $this->replaceProhibits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Same':
                return $this->replaceSame(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Before':
                return $this->replaceBefore(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'BeforeOrEqual':
                return $this->replaceBeforeOrEqual(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'After':
                return $this->replaceAfter(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'AfterOrEqual':
                return $this->replaceAfterOrEqual(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DateEquals':
                return $this->replaceDateEquals(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'EndsWith':
                return $this->replaceEndsWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DoesntEndWith':
                return $this->replaceDoesntEndWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'StartsWith':
                return $this->replaceStartsWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DoesntStartWith':
                return $this->replaceDoesntStartWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DoesntContain':
                return $this->replaceDoesntContain(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            default:
                return $message;
        }
    }

    protected function callReplacer(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
        Validator $validator,
    ): string {
        return $this->replacers[$rule](
            $message,
            $attribute,
            $rule,
            $parameters,
            $validator,
        );
    }

    protected function currentNumericRules(): vec<string> {
        return $this->numericRules;
    }

    private function registerRules(
        string $attribute,
        string $pattern,
        vec<\Hacklar\Rule> $rules,
    ): void {
        $checks = vec[];
        foreach ($rules as $rule) {
            if ($rule is \HackCompat\Validation\Check) $checks[] = $rule;
        }
        $this->rules[$attribute] =
            Vec\concat($this->rules[$attribute] ?? vec[], $checks);
        if (Str\contains($pattern, '*')) {
            $expanded = $this->implicitAttributes[$pattern] ?? keyset[];
            $expanded[] = $attribute;
            $this->implicitAttributes[$pattern] = $expanded;
        }
    }

    protected function validateAttribute(
        string $attribute,
        \HackCompat\Validation\Check $rule,
        mixed $value,
    ): void {
        $name = $rule->name;
        $parameters = $rule->parameters;
        if ($this->dependsOnOtherFields($name)) {
            $keys = $this->getExplicitKeys($attribute);
            if (!C\is_empty($keys))
                $parameters =
                    $this->replaceAsterisksInParameters($parameters, $keys);
        }
        if (!$this->isValidatable($name, $attribute, $value)) return;
        $this->numericRules = $this->defaultNumericRules;
        if ($rule->passes($this, $attribute, $value, $parameters)) return;
        $message = $rule->message;
        if ($message is null || C\contains($this->excludeRules, $name)) {
            $this->addFailure($attribute, $name, $parameters);
            return;
        }
        $this->add(
            $attribute,
            $this->makeReplacements($message, $attribute, $name, $parameters),
        );
        $this->recordFailure($attribute, $name, $parameters);
    }

    protected function dependsOnOtherFields(string $rule): bool {
        return C\contains($this->dependentRules, $rule);
    }

    // The keys a wildcard attribute matched, such as ["1"] for "items.1.id"
    // under "items.*.id".
    protected function getExplicitKeys(string $attribute): vec<string> {
        $pattern = Str\split($this->getPrimaryAttribute($attribute), '.');
        $segments = Str\split($attribute, '.');
        $keys = vec[];
        foreach ($pattern as $index => $part) {
            if ($part === '*' && C\contains_key($segments, $index))
                $keys[] = $segments[$index];
        }
        return $keys;
    }

    // The wildcard pattern an attribute was expanded from, or the attribute.
    protected function getPrimaryAttribute(string $attribute): string {
        foreach ($this->implicitAttributes as $pattern => $expanded) {
            if (C\contains_key($expanded, $attribute)) return $pattern;
        }
        return $attribute;
    }

    protected function replaceAsterisksInParameters(
        vec<string> $parameters,
        vec<string> $keys,
    ): vec<string> {
        return Vec\map($parameters, $field ==> {
            $result = '';
            $next = 0;
            foreach (Str\split($field, '*') as $index => $part) {
                if ($index > 0) {
                    $result .= $keys[$next] ?? '';
                    $next++;
                }
                $result .= $part;
            }
            return $result;
        });
    }

    protected function isValidatable(
        string $rule,
        string $attribute,
        mixed $value,
    ): bool {
        if (C\contains($this->excludeRules, $rule)) return true;
        return $this->presentOrRuleIsImplicit($rule, $attribute, $value) &&
            $this->passesOptionalCheck($attribute) &&
            $this->isNotNullIfMarkedAsNullable($rule, $attribute);
    }

    protected function presentOrRuleIsImplicit(
        string $rule,
        string $attribute,
        mixed $value,
    ): bool {
        if ($value is string && Str\trim($value) === '')
            return $this->isImplicit($rule);
        return $this->hasValue($attribute) || $this->isImplicit($rule);
    }

    protected function isImplicit(string $rule): bool {
        return C\contains($this->implicitRules, $rule);
    }

    protected function passesOptionalCheck(string $attribute): bool {
        return !$this->hasRule($attribute, 'Sometimes') ||
            $this->hasValue($attribute);
    }

    protected function isNotNullIfMarkedAsNullable(
        string $rule,
        string $attribute,
    ): bool {
        if ($this->isImplicit($rule) || !$this->hasRule($attribute, 'Nullable'))
            return true;
        return !$this->hasValue($attribute) ||
            $this->getValue($attribute) is nonnull;
    }

    protected function shouldStopValidating(string $attribute): bool {
        $messages = $this->activeErrors?->value ?? $this->errors;
        if ($this->hasRule($attribute, 'Bail'))
            return C\contains_key($messages, $attribute);
        $failed = $this->failedRules[$attribute] ?? dict[];
        return $this->hasRule($attribute, $this->implicitRules) &&
            C\any(Vec\keys($failed), $rule ==> $this->isImplicit($rule));
    }

    // Records that $attribute failed $rule with Laravel's message for it.
    public function addFailure(
        string $attribute,
        string $rule,
        vec<string> $parameters = vec[],
    ): void {
        if (C\contains($this->excludeRules, $rule)) {
            $this->excludeAttribute($attribute);
            return;
        }
        $this->add(
            $attribute,
            $this->makeReplacements(
                $this->getMessage($attribute, $rule),
                $attribute,
                $rule,
                $parameters,
            ),
        );
        $this->recordFailure($attribute, $rule, $parameters);
    }

    private function recordFailure(
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): void {
        $failed = $this->failedRules[$attribute] ?? dict[];
        $failed[$rule] = $parameters;
        $this->failedRules[$attribute] = $failed;
        if ($this->activeErrors is null) {
            $this->fieldFailedRules = $this->failedRules;
            $this->checkedErrors = null;
        }
    }

    protected function excludeAttribute(string $attribute): void {
        $this->excludeAttributes[] = $attribute;
        if ($this->activeErrors is null) {
            $this->fieldExcludeAttributes[] = $attribute;
            $this->checkedErrors = null;
        }
    }

    protected function shouldBeExcluded(string $attribute): bool {
        $prefix = '';
        foreach (Str\split($attribute, '.') as $segment) {
            $prefix .= $segment;
            if (C\contains_key($this->excludeAttributes, $prefix)) return true;
            $prefix .= '.';
        }
        return false;
    }

    // The top-level input whose attributes have no errors.
    public function valid(): dict<arraykey, mixed> {
        $invalid = $this->attributesThatHaveMessages();
        return Dict\filter_keys(
            $this->input,
            $key ==> !C\contains_key($invalid, (string)$key),
        );
    }

    // The values of the attributes that failed, nested as in the input.
    public function invalid(): dict<arraykey, mixed> {
        $this->errors();
        $result = dict[];
        foreach (Vec\keys($this->failedRules) as $attribute) {
            if (!$this->hasValue($attribute)) continue;
            $result = self::withPath(
                $result,
                self::validationSegments($attribute),
                $this->getValue($attribute),
            );
        }
        return $result;
    }

    protected function attributesThatHaveMessages(): keyset<string> {
        return Keyset\map(
            Vec\keys($this->errors()),
            $key ==> Str\split($key, '.')[0],
        );
    }

    // Each failed attribute's rules and their parameters.
    public function failed(): dict<string, dict<string, vec<string>>> {
        $this->errors();
        return $this->failedRules;
    }

    public function messages(): dict<string, vec<string>> {
        return $this->errors();
    }

    public function getMessageBag(): dict<string, vec<string>> {
        return $this->errors();
    }

    public function hasRule(string $attribute, RuleNames $rules): bool {
        return $this->getRule($attribute, $rules) is nonnull;
    }

    protected function getRule(
        string $attribute,
        RuleNames $rules,
    ): ?(string, vec<string>) {
        $names = $rules is string ? vec[$rules] : $rules;
        foreach ($this->rules[$attribute] ?? vec[] as $rule) {
            if (C\contains($names, $rule->name))
                return tuple($rule->name, $rule->parameters);
        }
        return null;
    }

    public function attributes(): dict<arraykey, mixed> {
        return $this->input;
    }

    // Replaces the input and checks the rules from setRules() against it.
    // Rules passed to field() already ran against the old input.
    public function setData(dict<arraykey, mixed> $data): this {
        $this->input = $data;
        $this->rules = $this->fieldRules;
        $this->implicitAttributes = dict[];
        foreach ($this->declaredRules as list($path, $rules)) {
            $this->register($path, $rules);
        }
        $this->checkedErrors = null;
        return $this;
    }

    // The value at a dot path; "\." escapes a dot inside a key. A path
    // that does not resolve that way is also read with every dot as a
    // separator, as Laravel's Arr::get does, so a key ending in a
    // backslash, such as "matrix.\.0", still resolves.
    public function getValue(string $attribute): mixed {
        list($found, $value) =
            self::lookup($this->input, self::validationSegments($attribute));
        if (!$found && Str\contains($attribute, '\\'))
            list($_, $value) =
                self::lookup($this->input, Str\split($attribute, '.'));
        return $value;
    }

    protected function hasValue(string $attribute): bool {
        return self::lookup(
            $this->input,
            self::validationSegments($attribute),
        )[0] ||
            (
                Str\contains($attribute, '\\') &&
                self::lookup($this->input, Str\split($attribute, '.'))[0]
            );
    }

    private static function lookup(
        mixed $node,
        vec<string> $segments,
    ): (bool, mixed) {
        foreach ($segments as $segment) {
            if (!($node is KeyedContainer<_, _>)) return tuple(false, null);
            $key = DataPath::key($node, $segment);
            if (!C\contains_key($node, $key)) return tuple(false, null);
            $node = $node[$key];
        }
        return tuple(true, $node);
    }

    public function setValue(string $attribute, mixed $value): void {
        $this->input = self::withPath(
            $this->input,
            self::validationSegments($attribute),
            $value,
        );
        $this->checkedErrors = null;
    }

    private static function withPath(
        dict<arraykey, mixed> $data,
        vec<string> $segments,
        mixed $value,
    ): dict<arraykey, mixed> {
        $key = DataPath::key($data, $segments[0]);
        if (C\count($segments) === 1) {
            $data[$key] = $value;
            return $data;
        }
        $child = $data[$key] ?? null;
        $data[$key] = self::withPath(
            $child is KeyedContainer<_, _> ? dict($child) : dict[],
            Vec\drop($segments, 1),
            $value,
        );
        return $data;
    }

    public function getRules(
    ): dict<string, vec<\HackCompat\Validation\Check>> {
        return $this->rules;
    }

    public function getRulesWithoutPlaceholders(
    ): dict<string, vec<\HackCompat\Validation\Check>> {
        return $this->rules;
    }

    // Replaces the rules set with setRules() and addRules(). They are
    // checked whenever the errors are read, after the field() rules.
    public function setRules(dict<string, vec<\Hacklar\Rule>> $rules): this {
        $this->declaredRules = vec[];
        $this->rules = $this->fieldRules;
        $this->implicitAttributes = dict[];
        $this->addRules($rules);
        return $this;
    }

    public function appendRules(dict<string, vec<\Hacklar\Rule>> $rules): this {
        $this->addRules($rules);
        return $this;
    }

    public function addRules(dict<string, vec<\Hacklar\Rule>> $rules): void {
        foreach ($rules as $path => $list) {
            $this->declaredRules[] = tuple($path, $list);
            $this->register($path, $list);
        }
        $this->checkedErrors = null;
    }

    private function register(string $path, vec<\Hacklar\Rule> $rules): void {
        $this->walk(
            $this->input,
            self::validationSegments($path),
            0,
            vec[],
            $rules,
            true,
            $path,
            true,
        );
    }

    public function whenPasses(
        (function(Validator): void) $callback,
        ?(function(Validator): void) $default = null,
    ): this {
        if ($this->passes()) {
            $callback($this);
        } else if ($default is nonnull) {
            $default($this);
        }
        return $this;
    }

    public function whenFails(
        (function(Validator): void) $callback,
        ?(function(Validator): void) $default = null,
    ): this {
        if ($this->fails()) {
            $callback($this);
        } else if ($default is nonnull) {
            $default($this);
        }
        return $this;
    }

    // Throws when validation fails, and returns the validated input.
    public function validate(): dict<arraykey, mixed> {
        return $this->validated();
    }

    public function validateWithBag(string $errorBag): dict<arraykey, mixed> {
        try {
            return $this->validate();
        } catch (ValidationException $e) {
            $e->errorBag = $errorBag;
            throw $e;
        }
    }

    // Messages keyed "attribute.rule", "rule" or "attribute"; * matches
    // one path segment.
    public function setCustomMessages(dict<string, string> $messages): this {
        foreach ($messages as $key => $message)
            $this->customMessages[$key] = $message;
        $this->checkedErrors = null;
        return $this;
    }

    public function setAttributeNames(dict<string, string> $attributes): this {
        $this->customAttributes = $attributes;
        $this->checkedErrors = null;
        return $this;
    }

    public function addCustomAttributes(
        dict<string, string> $attributes,
    ): this {
        foreach ($attributes as $key => $name)
            $this->customAttributes[$key] = $name;
        $this->checkedErrors = null;
        return $this;
    }

    public function setImplicitAttributesFormatter(
        ?(function(string): string) $formatter = null,
    ): this {
        $this->implicitAttributesFormatter = $formatter;
        $this->checkedErrors = null;
        return $this;
    }

    public function setValueNames(
        dict<string, dict<string, string>> $values,
    ): this {
        $this->customValues = $values;
        $this->checkedErrors = null;
        return $this;
    }

    public function addCustomValues(
        dict<string, dict<string, string>> $customValues,
    ): this {
        foreach ($customValues as $key => $values)
            $this->customValues[$key] = $values;
        $this->checkedErrors = null;
        return $this;
    }

    public function setFallbackMessages(dict<string, string> $messages): void {
        $this->fallbackMessages = $messages;
        $this->checkedErrors = null;
    }

    public function addExtensions(
        dict<string, ValidatorExtension> $extensions,
    ): void {
        foreach ($extensions as $rule => $extension)
            $this->addExtension($rule, $extension);
    }

    public function addImplicitExtensions(
        dict<string, ValidatorExtension> $extensions,
    ): void {
        foreach ($extensions as $rule => $extension)
            $this->addImplicitExtension($rule, $extension);
    }

    public function addDependentExtensions(
        dict<string, ValidatorExtension> $extensions,
    ): void {
        foreach ($extensions as $rule => $extension)
            $this->addDependentExtension($rule, $extension);
    }

    // Registers a custom rule. Use it with Validator::extension().
    public function addExtension(
        string $rule,
        ValidatorExtension $extension,
    ): void {
        $this->extensions[self::snake($rule)] = $extension;
        $this->checkedErrors = null;
    }

    public function addImplicitExtension(
        string $rule,
        ValidatorExtension $extension,
    ): void {
        $this->addExtension($rule, $extension);
        $this->implicitRules[] = self::studly($rule);
    }

    public function addDependentExtension(
        string $rule,
        ValidatorExtension $extension,
    ): void {
        $this->addExtension($rule, $extension);
        $this->dependentRules[] = self::studly($rule);
    }

    public function addReplacers(
        dict<string, ValidatorReplacer> $replacers,
    ): void {
        foreach ($replacers as $rule => $replacer)
            $this->addReplacer($rule, $replacer);
    }

    public function addReplacer(
        string $rule,
        ValidatorReplacer $replacer,
    ): void {
        $this->replacers[self::snake($rule)] = $replacer;
        $this->checkedErrors = null;
    }

    // A rule that runs the extension registered under $rule. PHP Laravel
    // reaches extensions through __call; here the rule names one explicitly.
    public static function extension(
        string $rule,
        vec<string> $parameters = vec[],
    ): \HackCompat\Validation\Check {
        return new \HackCompat\Validation\Check(
            self::studly($rule),
            $parameters,
            ($validator, $attribute, $value, $parameters) ==>
                $validator->callExtension(
                    self::snake($rule),
                    $attribute,
                    $value,
                    $parameters,
                ),
        );
    }

    protected function callExtension(
        string $rule,
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $extension = $this->extensions[$rule] ?? null;
        if ($extension is null)
            throw new \BadMethodCallException(
                'Method Illuminate\\Validation\\Validator::validate'.
                self::studly($rule).
                ' does not exist.',
            );
        return $extension($attribute, $value, $parameters, $this);
    }

    public function ensureExponentWithinAllowedRangeUsing(
        (function(int, string, string): bool) $callback,
    ): this {
        $this->ensureExponentWithinAllowedRangeUsing = $callback;
        return $this;
    }

    private static function studly(string $value): string {
        return Str\join(
            Vec\map(
                Vec\filter(
                    Regex\split(
                        Str\replace_every($value, dict['-' => ' ', '_' => ' ']),
                        re"/\s+/",
                    ),
                    $word ==> $word !== '',
                ),
                $word ==> Str\capitalize($word),
            ),
            '',
        );
    }
}
