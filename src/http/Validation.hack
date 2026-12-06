namespace Lara;

use namespace HH\Lib\{C, Str};

final class ValidationError extends \RuntimeException {
  public function __construct(public dict<string, vec<string>> $errors) {
    parent::__construct('The submitted data is invalid');
  }
}

type Rule = (function(mixed): ?string);

final class Validation {
  private dict<string, vec<string>> $errors = dict[];

  public function __construct(private dict<arraykey, mixed> $input) {}

  public static function text(int $max): Rule {
    return $v ==> $v is string && Str\trim($v) !== '' && Str\length($v) <= $max
      ? null
      : 'Enter text of at most '.(string)$max.' bytes.';
  }
  public static function email(): Rule {
    return $v ==>
      $v is string && \filter_var($v, \FILTER_VALIDATE_EMAIL) !== false
        ? null
        : 'Enter a valid email address.';
  }
  public static function positiveInteger(): Rule {
    return $v ==> $v is int && $v > 0 ? null : 'Enter a positive integer.';
  }
  public static function required(): Rule {
    return $v ==> $v is null ||
      ($v is string && Str\trim($v) === '') ||
      (($v is vec<_> || $v is dict<_, _>) && C\is_empty($v))
      ? 'This field is required.'
      : null;
  }
  public static function nullable(Rule $rule): Rule {
    return $v ==> $v is null ? null : $rule($v);
  }
  public static function oneOf(keyset<arraykey> $allowed): Rule {
    return $v ==> $v is arraykey && C\contains($allowed, $v)
      ? null
      : 'Select a supported value.';
  }
  public static function number(num $min, num $max): Rule {
    invariant($min <= $max, 'Invalid numeric range');
    return $v ==> $v is num && $v >= $min && $v <= $max
      ? null
      : 'Enter a number in the allowed range.';
  }
  public static function listOf(int $min, int $max): Rule {
    invariant($min >= 0 && $min <= $max, 'Invalid list size');
    return $v ==> $v is vec<_> && C\count($v) >= $min && C\count($v) <= $max
      ? null
      : 'Provide a list of the allowed size.';
  }
  public static function distinct(): Rule {
    return $v ==> {
      if (!($v is vec<_>)) return 'Expected a list.';
      $seen = keyset[];
      foreach ($v as $item) {
        if (!($item is arraykey) || C\contains($seen, $item))
          return 'List values must be distinct strings or integers.';
        $seen[] = $item;
      }
      return null;
    };
  }
  public static function pattern(
    \HH\Lib\Regex\Pattern<\HH\Lib\Regex\Match> $pattern,
  ): Rule {
    return $v ==> $v is string && \HH\Lib\Regex\matches($v, $pattern)
      ? null
      : 'The format is invalid.';
  }
  public static function accepted(): Rule {
    return $v ==> $v === true ||
      $v === 1 ||
      ($v is string && C\contains(keyset['yes', 'on', '1', 'true'], $v))
      ? null
      : 'This field must be accepted.';
  }
  public static function date(): Rule {
    return $v ==> {
      if (
        !($v is string) ||
        !\HH\Lib\Regex\matches($v, re'/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/D')
      ) return 'Enter a date as YYYY-MM-DD.';
      $parts = Str\split($v, '-');
      return \checkdate((int)$parts[1], (int)$parts[2], (int)$parts[0])
        ? null
        : 'Enter a valid calendar date.';
    };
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
    vec<Rule> $rules,
  ): void {
    if ($when($this->input)) $this->field($field, $rules);
  }
  public function field(string $path, vec<Rule> $rules): void {
    $this->walk($this->input, Str\split($path, '.'), 0, '', $rules);
  }
  private function walk(
    mixed $node,
    vec<string> $path,
    int $i,
    string $prefix,
    vec<Rule> $rules,
  ): void {
    if ($i === C\count($path)) {
      foreach ($rules as $rule) {
        $error = $rule($node);
        if ($error is nonnull) $this->add($prefix, $error);
      }
      return;
    }
    $key = $path[$i];
    $prefix = $prefix === '' ? '' : $prefix.'.';
    if ($key === '*') {
      if (!($node is vec<_>) && !($node is dict<_, _>)) {
        $this->add(Str\trim_right($prefix, '.'), 'Expected a list.');
        return;
      }
      foreach ($node as $index => $item)
        $this->walk($item, $path, $i + 1, $prefix.(string)$index, $rules);
    } else {
      $item = $node is dict<_, _>
        ? ($node[$key] ?? null)
        : (
            $node is vec<_> && (string)(int)$key === $key
              ? ($node[(int)$key] ?? null)
              : null
          );
      $this->walk($item, $path, $i + 1, $prefix.$key, $rules);
    }
  }
  public function add(string $field, string $message): void {
    $messages = $this->errors[$field] ?? vec[];
    $messages[] = $message;
    $this->errors[$field] = $messages;
  }
  // Pass application-defined table and column names. Values are parameterized.
  public async function presence(
    Executor $db,
    string $field,
    string $table,
    string $column,
    Scalar $value,
    bool $mustExist,
  ): Awaitable<void> {
    $result = await $db->execute(
      Sql::raw('SELECT 1 AS present FROM ')->then(Sql::identifier($table))
        ->then(Sql::raw(' WHERE '))
        ->then(Sql::compare($column, Comparison::EQ, $value))
        ->then(Sql::raw(' LIMIT 1')),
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
    if (!C\is_empty($this->errors)) throw new ValidationError($this->errors);
  }
}
