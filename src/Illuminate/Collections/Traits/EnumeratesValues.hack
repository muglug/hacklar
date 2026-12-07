namespace Illuminate\Support\Traits;

use namespace HH\Lib\{C, Str};

// The helpers Laravel's Collection and LazyCollection share through
// EnumeratesValues: the where operators over an accessor, callback
// combinators and PHP's loose comparison and ordering. The public
// methods stay on each class, as their return types differ.
trait EnumeratesValues {
    use Conditionable;

    // Laravel's operatorForWhere over an accessor.
    protected function operatorForWhere<T>(
        (function(T): mixed) $key,
        string $operator,
        mixed $value,
    ): (function(T, mixed): bool) {
        return ($item, $_) ==> {
            $retrieved = $key($item);
            switch ($operator) {
                case '!=':
                case '<>':
                    return !self::loose($retrieved, $value);
                case '<':
                    return self::spaceship($retrieved, $value) < 0;
                case '>':
                    return self::spaceship($retrieved, $value) > 0;
                case '<=':
                    return self::spaceship($retrieved, $value) <= 0;
                case '>=':
                    return self::spaceship($retrieved, $value) >= 0;
                case '===':
                    return $retrieved === $value;
                case '!==':
                    return $retrieved !== $value;
                case '<=>':
                    return self::spaceship($retrieved, $value) !== 0;
                default:
                    return self::loose($retrieved, $value);
            }
        };
    }

    // A callback inverting the given one.
    protected function negate<T1, T2>(
        (function(T1, T2): bool) $callback,
    ): (function(T1, T2): bool) {
        return ($first, $second) ==> !$callback($first, $second);
    }

    // A callback that strictly compares items with the value.
    protected function equality(mixed $value): (function(mixed): bool) {
        return $item ==> $item === $value;
    }

    protected function identity<T>(): (function(T): T) {
        return $value ==> $value;
    }

    private static function inValues(
        mixed $value,
        vec<mixed> $values,
        bool $strict,
    ): bool {
        return C\any(
            $values,
            $other ==>
                $strict ? $other === $value : self::loose($other, $value),
        );
    }

    // PHP's loose == for scalars; containers and objects compare strictly.
    private static function loose(mixed $a, mixed $b): bool {
        if ($a === $b) return true;
        if ($a is null || $b is null)
            return !self::truthy($a is null ? $b : $a);
        if ($a is bool || $b is bool)
            return self::truthy($a) === self::truthy($b);
        if ($a is num && $b is num) return (float)$a === (float)$b;
        if ($a is num && $b is string)
            return
                \is_numeric($b) ? (float)$a === (float)$b : (string)$a === $b;
        if ($a is string && $b is num) return self::loose($b, $a);
        if ($a is string && $b is string)
            return
                \is_numeric($a) && \is_numeric($b) && (float)$a === (float)$b;
        return false;
    }

    private static function spaceship(mixed $a, mixed $b): int {
        if ($a is num && $b is num) return $a < $b ? -1 : ($a > $b ? 1 : 0);
        if ($a is null && $b is null) return 0;
        if ($a is null) return -1;
        if ($b is null) return 1;
        if ($a is bool && $b is bool) return (int)$a - (int)$b;
        if (self::number($a) is nonnull && self::number($b) is nonnull)
            return self::spaceship(self::number($a), self::number($b));
        return Str\compare(self::stringOf($a), self::stringOf($b)) <=> 0;
    }

    private static function number(mixed $value): ?num {
        if ($value is num) return $value;
        if ($value is string && \is_numeric($value)) return (float)$value;
        return null;
    }

    private static function stringOf(mixed $value): string {
        if ($value is string) return $value;
        if ($value is int || $value is float) return (string)$value;
        if ($value is bool) return $value ? '1' : '';
        if ($value is null) return '';
        if ($value is \StringishObject) return $value->__toString();
        return '';
    }

    private static function arrayable(mixed $value): mixed {
        if ($value is \Illuminate\Contracts\Support\Arrayable<_, _>)
            return $value->toArray();
        return $value;
    }
}
