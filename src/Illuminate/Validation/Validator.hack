namespace Illuminate\Validation;

use namespace HH\Lib\{C, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Support\ValidatedInput;
use type Hacklar\{DataPath, PrecognitiveFields, ValidationSelection};

type AfterValidationCallback = (function(Validator): void);
case type AfterValidationCallbacks = AfterValidationCallback
    | vec<AfterValidationCallback>;

final class Validator {
    private dict<string, vec<string>> $errors = dict[];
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
        $this->walk(
            $this->input,
            self::validationSegments($path),
            0,
            vec[],
            $rules,
            true,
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
    ): void {
        if ($this->shouldStop()) return;

        if ($i === C\count($path)) {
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
            );
            $bail = C\any(
                $rules,
                $rule ==> $rule is \Hacklar\ValidationRule && $rule->bail,
            );
            foreach ($rules as $rule) {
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
                    $name = Str\join(
                        Vec\map($concrete, $key ==> (string)$key),
                        '.',
                    );
                    $this->add($name, $error);
                    if ($bail || $implicit) break;
                }
            }
            $selection->selected = $present;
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
                );
                if ($this->shouldStop()) break;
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

        $messages = $this->errors[$field] ?? vec[];
        $messages[] = $message;
        $this->errors[$field] = $messages;
        $this->checkedErrors = null;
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
        return $this->stopOnFirstFailure && !C\is_empty($this->errors);
    }

    private function runAfterCallbacks(): dict<string, vec<string>> {
        // Eager rule errors persist across runs. Callback errors belong to this run.
        $active = new Ref($this->errors);
        $this->activeErrors = $active;
        $this->checkedErrors = null;
        try {
            foreach ($this->afterCallbacks as $callback)
                $callback($this);
            $this->checkedErrors = $active->value;
            return $active->value;
        } finally {
            $this->activeErrors = null;
        }
    }

    public function check(): void {
        $errors = $this->errors();
        if (!C\is_empty($errors))
            throw new \Illuminate\Validation\ValidationException($errors);
    }
}
