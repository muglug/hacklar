namespace Illuminate\Validation;

use namespace HH\Lib\{C, Str};
final class Validator {
    private dict<string, vec<string>> $errors = dict[];

    public function __construct(private dict<arraykey, mixed> $input) {}

    public static function text(int $max): \Lara\Rule {
        return new \Lara\ValidationRule(
            $v ==> $v is string && \mb_strlen($v, 'UTF-8') <= $max
                ? null
                : 'Enter text of at most '.(string)$max.' characters.',
        );
    }
    public static function email(): \Lara\Rule {
        return new \Lara\ValidationRule(
            $v ==> $v is string &&
                \filter_var($v, \FILTER_VALIDATE_EMAIL) !== false
                ? null
                : 'Enter a valid email address.',
        );
    }
    public static function positiveInteger(): \Lara\Rule {
        return new \Lara\ValidationRule(
            $v ==>
                \filter_var($v, \FILTER_VALIDATE_INT) !== false && (int)$v > 0
                    ? null
                    : 'Enter a positive integer.',
        );
    }
    public static function required(): \Lara\Rule {
        return new \Lara\ValidationRule(
            $v ==> $v is null ||
                ($v is string && Str\trim($v) === '') ||
                (($v is vec<_> || $v is dict<_, _>) && C\is_empty($v))
                ? 'This field is required.'
                : null,
            true,
        );
    }
    public static function nullable(\Lara\Rule $rule): \Lara\Rule {
        return new \Lara\ValidationRule(
            $v ==> $v is null
                ? null
                : (
                    $rule is \Lara\ValidationRule
                        ? ($rule->validate)($v)
                        : $rule($v)
                ),
            false,
            true,
        );
    }
    public static function oneOf(keyset<arraykey> $allowed): \Lara\Rule {
        return new \Lara\ValidationRule(
            $v ==> ($v is string || $v is num || $v is bool) &&
                C\any($allowed, $a ==> (string)$a === (string)$v)
                ? null
                : 'Select a supported value.',
        );
    }
    public static function number(num $min, num $max): \Lara\Rule {
        invariant($min <= $max, 'Invalid numeric range');
        return new \Lara\ValidationRule(
            $v ==> ($v is num || $v is string) &&
                \is_numeric($v) &&
                (float)$v >= $min &&
                (float)$v <= $max
                ? null
                : 'Enter a number in the allowed range.',
        );
    }
    public static function listOf(int $min, int $max): \Lara\Rule {
        invariant($min >= 0 && $min <= $max, 'Invalid list size');
        return new \Lara\ValidationRule(
            $v ==> $v is vec<_> && C\count($v) >= $min && C\count($v) <= $max
                ? null
                : 'Provide a list of the allowed size.',
        );
    }
    public static function distinct(): \Lara\Rule {
        return new \Lara\ValidationRule($v ==> {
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
    ): \Lara\Rule {
        return new \Lara\ValidationRule(
            $v ==> $v is string && \HH\Lib\Regex\matches($v, $pattern)
                ? null
                : 'The format is invalid.',
        );
    }
    public static function accepted(): \Lara\Rule {
        return new \Lara\ValidationRule(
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
    public static function date(): \Lara\Rule {
        return new \Lara\ValidationRule($v ==> {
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
            !C\contains_key($this->input, $field) ||
            !C\contains_key($this->input, $other) ||
            $this->input[$field] !== $this->input[$other]
        )
            $this->add($field, 'The two fields must match.');
    }
    public function sometimes(
        string $field,
        (function(dict<arraykey, mixed>): bool) $when,
        vec<\Lara\Rule> $rules,
    ): void {
        if ($when($this->input)) $this->field($field, $rules);
    }
    public function field(string $path, vec<\Lara\Rule> $rules): void {
        $this->walk($this->input, Str\split($path, '.'), 0, '', $rules, true);
    }
    private function walk(
        mixed $node,
        vec<string> $path,
        int $i,
        string $prefix,
        vec<\Lara\Rule> $rules,
        bool $present,
    ): void {
        if ($i === C\count($path)) {
            $nullable = C\any(
                $rules,
                $rule ==> $rule is \Lara\ValidationRule && $rule->nullable,
            );
            foreach ($rules as $rule) {
                $implicit = $rule is \Lara\ValidationRule && $rule->implicit;
                if (
                    !$implicit &&
                    (
                        !$present ||
                        ($node is string && Str\trim($node) === '') ||
                        ($nullable && $node is null)
                    )
                ) continue;
                $error = $rule is \Lara\ValidationRule
                    ? ($rule->validate)($node)
                    : $rule($node);
                if ($error is nonnull) $this->add($prefix, $error);
            }
            return;
        }
        $key = $path[$i];
        $prefix = $prefix === '' ? '' : $prefix.'.';
        if ($key === '*') {
            if (!($node is vec<_>) && !($node is dict<_, _>)) {
                return;
            }
            foreach ($node as $index => $item)
                $this->walk(
                    $item,
                    $path,
                    $i + 1,
                    $prefix.(string)$index,
                    $rules,
                    true,
                );
        } else {
            $item = $node is dict<_, _>
                ? ($node[$key] ?? null)
                : (
                    $node is vec<_> && (string)(int)$key === $key
                        ? ($node[(int)$key] ?? null)
                        : null
                );
            $exists = $node is dict<_, _>
                ? C\contains_key($node, $key)
                : (
                    $node is vec<_> &&
                    (string)(int)$key === $key &&
                    C\contains_key($node, (int)$key)
                );
            $this->walk(
                $item,
                $path,
                $i + 1,
                $prefix.$key,
                $rules,
                $present && $exists,
            );
        }
    }
    public function add(string $field, string $message): void {
        $messages = $this->errors[$field] ?? vec[];
        $messages[] = $message;
        $this->errors[$field] = $messages;
    }
    // Pass application-defined table and column names. Values are parameterized.
    public async function presence(
        \Lara\Executor $db,
        string $field,
        string $table,
        string $column,
        \Lara\Scalar $value,
        bool $mustExist,
    ): Awaitable<void> {
        $result = await $db->execute(
            \Lara\Sql::raw('SELECT 1 AS present FROM ')
                ->then(\Lara\Sql::identifier($table))
                ->then(\Lara\Sql::raw(' WHERE '))
                ->then(
                    \Lara\Sql::compare($column, \Lara\Comparison::EQ, $value),
                )
                ->then(\Lara\Sql::raw(' LIMIT 1')),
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
    public function check(): void {
        if (!C\is_empty($this->errors))
            throw new \Illuminate\Validation\ValidationException($this->errors);
    }
}
