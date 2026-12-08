namespace HackCompat\Validation;

use namespace HH\Lib\Vec;

// Helpers for the rule objects' constructors, which take Laravel's array,
// Arrayable or variadic forms.
final abstract class RuleValueList {
    // The values of $values followed by $rest.
    public static function values(
        RuleValues $values,
        vec<RuleValue> $rest,
    ): vec<RuleValue> {
        return Vec\concat(
            self::list($values) ?? vec[self::single($values)],
            $rest,
        );
    }

    // One value, which list() has found is not a list.
    public static function single(RuleValues $value): RuleValue {
        if (
            $value is Container<_> ||
            $value is \Illuminate\Contracts\Support\Arrayable<_, _>
        )
            throw new \InvalidArgumentException('Expected one rule value.');
        return $value;
    }

    // The values of a list, Container or Arrayable, or null for one value.
    public static function list(RuleValues $values): ?vec<RuleValue> {
        if ($values is \Illuminate\Contracts\Support\Arrayable<_, _>)
            return Vec\map($values->toArray(), $value ==> self::value($value));
        if ($values is Container<_>) return vec($values);
        return null;
    }

    // A value from an Arrayable.
    private static function value(mixed $value): RuleValue {
        if ($value is null || $value is arraykey || $value is float)
            return $value;
        if ($value is bool) return $value;
        throw new \InvalidArgumentException('Rule values must be scalars.');
    }

    // The field names of $fields followed by $rest.
    public static function fields(
        RuleFields $fields,
        vec<string> $rest,
    ): vec<string> {
        return $fields is string
            ? Vec\concat(vec[$fields], $rest)
            : Vec\concat(vec($fields), $rest);
    }

    // A value as PHP's (string) cast writes it.
    public static function string(RuleValue $value): string {
        if ($value is bool) return $value ? '1' : '';
        return $value is null ? '' : (string)$value;
    }

    // A value as the dependent rules write it: null, true and false by
    // name, as Laravel's json_encode() and match forms do.
    public static function dependent(RuleValue $value): string {
        if ($value is null) return 'null';
        if ($value is bool) return $value ? 'true' : 'false';
        return (string)$value;
    }

    // Laravel's '"'.str_replace('"', '""', $value).'"' for In-style rules.
    public static function quoted(RuleValue $value): string {
        return '"'.\HH\Lib\Str\replace(self::string($value), '"', '""').'"';
    }

    // Whether a condition holds.
    public static function holds(RuleCondition $condition): bool {
        return $condition is bool ? $condition : $condition();
    }
}
