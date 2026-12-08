namespace HackCompat\JsonSchema;

use namespace HH\Lib\{C, Dict, Str, Vec};

// PHP's array and scalar handling for the untyped JSON Schema values that
// Illuminate\JsonSchema reads. A PHP array is a vec or a dict here.
final abstract class SchemaValue {
    // Whether the value is a PHP array: a vec or a dict.
    public static function isArray(mixed $value): bool {
        return $value is vec<_> || $value is dict<_, _>;
    }

    // Whether the value is an array whose keys are 0, 1, 2... in order, as
    // PHP's array_is_list decides.
    public static function isList(mixed $value): bool {
        if ($value is vec<_>) {
            return true;
        }
        if (!($value is dict<_, _>)) {
            return false;
        }
        $index = 0;
        foreach ($value as $key => $_) {
            if ($key !== $index) {
                return false;
            }
            $index++;
        }
        return true;
    }

    // The values of an array in order, or an empty list for anything else.
    public static function values(mixed $value): vec<mixed> {
        if ($value is vec<_>) {
            return $value;
        }
        if ($value is dict<_, _>) {
            return vec($value);
        }
        return vec[];
    }

    // An array as a schema keyed by string, or an empty one for anything
    // else.
    public static function schema(mixed $value): dict<string, mixed> {
        if (!self::isArray($value)) {
            return dict[];
        }
        $schema = dict[];
        foreach (($value as KeyedContainer<_, _>) as $key => $item) {
            $schema[(string)$key] = $item;
        }
        return $schema;
    }

    // The value as PHP's (string) cast and string interpolation write it.
    public static function string(mixed $value): string {
        if ($value is string) {
            return $value;
        }
        if ($value is bool) {
            return $value ? '1' : '';
        }
        if ($value is int || $value is float) {
            return (string)$value;
        }
        return $value is null ? '' : 'Array';
    }

    // The value as PHP's (int) cast reads it.
    public static function int(mixed $value): int {
        if ($value is int) {
            return $value;
        }
        if ($value is float) {
            return (int)$value;
        }
        if ($value is bool) {
            return $value ? 1 : 0;
        }
        if ($value is string) {
            return Str\to_int($value) ??
                (\is_numeric($value) ? (int)(float)$value : 0);
        }
        return
            self::isArray($value) && !C\is_empty(self::values($value)) ? 1 : 0;
    }

    // The value as PHP's (bool) cast reads it.
    public static function truthy(mixed $value): bool {
        if ($value is bool) {
            return $value;
        }
        if ($value is null) {
            return false;
        }
        if ($value is int) {
            return $value !== 0;
        }
        if ($value is float) {
            return $value !== 0.0;
        }
        if ($value is string) {
            return $value !== '' && $value !== '0';
        }
        return !self::isArray($value) || !C\is_empty(self::values($value));
    }

    // A numeric string as PHP's ($value + 0) reads it: an int when it
    // spells one, otherwise a float.
    public static function number(string $value): num {
        return Str\to_int($value) ?? (float)$value;
    }

    // The keys of an array, as strings.
    public static function keys(mixed $value): vec<string> {
        if (!($value is KeyedContainer<_, _>)) {
            return vec[];
        }
        return Vec\map(Vec\keys($value), $key ==> (string)$key);
    }

    // An array with its object keys sorted, recursively, so that key order
    // does not affect strict comparison. Lists keep their order.
    public static function normalize(mixed $value): mixed {
        if ($value is vec<_>) {
            return Vec\map($value, $item ==> self::normalize($item));
        }
        if (!($value is dict<_, _>)) {
            return $value;
        }
        $value = Dict\map($value, $item ==> self::normalize($item));
        if (self::isList($value)) {
            return $value;
        }
        return Dict\sort_by_key(
            $value,
            ($a, $b) ==> Str\compare((string)$a, (string)$b),
        );
    }
}
