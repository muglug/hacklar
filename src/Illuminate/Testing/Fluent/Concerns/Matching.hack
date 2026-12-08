namespace Illuminate\Testing\Fluent\Concerns;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Support\Collection;
use type Illuminate\Testing\Assert as PHPUnit;
use type Illuminate\Testing\Fluent\AssertableJson;

// where()'s expected value: a JSON value, an Arrayable, or a callback
// that receives the actual value (a Collection for arrays).
case type WhereExpectation = null
    | bool
    | int
    | float
    | string
    | KeyedContainer<arraykey, mixed>
    | Arrayable<arraykey, mixed>
    | (function(mixed): bool);

// One value whereContains() looks for, or a callback one element passes.
case type ContainsValue = null
    | bool
    | int
    | float
    | string
    | (function(mixed): bool);

// whereContains()'s expectation: one value or a list of them.
case type ContainsExpectation = ContainsValue | vec<ContainsValue>;

// whereType()'s expected types: a list, or names joined by |.
case type ExpectedTypes = string | vec<string>;

/**
 * Laravel's Matching concern. Closures are typed callbacks in the
 * expectation case types, as Hack cannot tell a Closure from a value at
 * runtime otherwise. Hack enums are their values, so enum_value() needs
 * no counterpart. whereType() names Hack arrays (vec, dict, keyset)
 * "array", as PHP's gettype() does for arrays.
 */
trait Matching {
    abstract protected function dotPath(string $key = ''): string;

    abstract public function has(
        arraykey $key,
        ?HasLength $length = null,
        ?(function(AssertableJson): mixed) $callback = null,
    ): this;

    abstract protected function prop(?string $key = null): mixed;

    // Asserts that the property matches the expected value.
    public function where(string $key, WhereExpectation $expected): this {
        $this->has($key);
        $actual = $this->prop($key);
        if (
            $expected is null ||
            $expected is bool ||
            $expected is int ||
            $expected is float ||
            $expected is string ||
            $expected is KeyedContainer<_, _>
        ) {
            $value = $expected;
        } else if ($expected is Arrayable<_, _>) {
            $value = $expected->toArray();
        } else {
            PHPUnit::assertTrue(
                $expected(self::collect($actual)),
                'Property ['.
                $this->dotPath($key).
                '] was marked as invalid using a closure.',
            );
            return $this;
        }
        PHPUnit::assertSame(
            self::ensureSorted($value),
            self::ensureSorted($actual),
            'Property ['.
            $this->dotPath($key).
            '] does not match the expected value.',
        );
        return $this;
    }

    // Asserts that the property does not match the expected value.
    public function whereNot(string $key, WhereExpectation $expected): this {
        $this->has($key);
        $actual = $this->prop($key);
        if (
            $expected is null ||
            $expected is bool ||
            $expected is int ||
            $expected is float ||
            $expected is string ||
            $expected is KeyedContainer<_, _>
        ) {
            $value = $expected;
        } else if ($expected is Arrayable<_, _>) {
            $value = $expected->toArray();
        } else {
            PHPUnit::assertFalse(
                $expected(self::collect($actual)),
                'Property ['.
                $this->dotPath($key).
                '] was marked as invalid using a closure.',
            );
            return $this;
        }
        PHPUnit::assertNotSame(
            self::ensureSorted($value),
            self::ensureSorted($actual),
            Str\format(
                'Property [%s] contains a value that should be missing: [%s, %s]',
                $this->dotPath($key),
                $key,
                self::stringify($value),
            ),
        );
        return $this;
    }

    // Asserts that the property is null.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function whereNull(string $key): this {
        $this->has($key);
        PHPUnit::assertNull(
            $this->prop($key),
            'Property ['.$this->dotPath($key).'] should be null.',
        );
        return $this;
    }

    // Asserts that the property is not null.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function whereNotNull(string $key): this {
        $this->has($key);
        PHPUnit::assertNotNull(
            $this->prop($key),
            'Property ['.$this->dotPath($key).'] should not be null.',
        );
        return $this;
    }

    // Asserts that all properties match their expected values.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function whereAll(
        KeyedContainer<string, WhereExpectation> $bindings,
    ): this {
        foreach ($bindings as $key => $value)
            $this->where($key, $value);
        return $this;
    }

    // Asserts that the property is of the expected type.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function whereType(string $key, ExpectedTypes $expected): this {
        $this->has($key);
        $actual = $this->prop($key);
        $types = $expected is string ? Str\split($expected, '|') : $expected;
        PHPUnit::assertContains(
            self::typeName($actual),
            $types,
            'Property ['.
            $this->dotPath($key).
            '] is not of expected type ['.
            Str\join($types, '|').
            '].',
        );
        return $this;
    }

    // Asserts that all properties are of their expected types.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function whereAllType(
        KeyedContainer<string, ExpectedTypes> $bindings,
    ): this {
        foreach ($bindings as $key => $value)
            $this->whereType($key, $value);
        return $this;
    }

    // Asserts that the property contains the expected values; for a
    // list of objects, $key names the field to search.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function whereContains(
        string $key,
        ContainsExpectation $expected,
    ): this {
        $source = $this->prop($key) ?? $this->prop();
        $actual = $source is KeyedContainer<_, _> ? vec($source) : vec[$source];
        $searches = $expected is null
            ? vec[]
            : ($expected is vec<_> ? $expected : vec[$expected]);
        $missing = Vec\filter($searches, $search ==> {
            if (
                $search is null ||
                $search is bool ||
                $search is int ||
                $search is float ||
                $search is string
            ) {
                return !C\any(
                    $actual,
                    $item ==> self::field($item, $key) === $search,
                ) &&
                    !C\contains($actual, $search);
            }
            return !C\any($actual, $item ==> $search($item));
        });
        $closures = C\any(
            $missing,
            $search ==> !(
                $search is null ||
                $search is bool ||
                $search is int ||
                $search is float ||
                $search is string
            ),
        );
        if ($closures) {
            PHPUnit::assertEmpty(
                $missing,
                'Property ['.
                $key.
                '] does not contain a value that passes the truth test within the given closure.',
            );
        } else {
            PHPUnit::assertEmpty(
                $missing,
                'Property ['.
                $key.
                '] does not contain ['.
                Str\join(Vec\map($missing, $v ==> self::stringify($v)), ', ').
                '].',
            );
        }
        return $this;
    }

    // Arrays reach closures as Collections, as in Laravel.
    private static function collect(mixed $actual): mixed {
        return
            $actual is KeyedContainer<_, _> ? new Collection($actual) : $actual;
    }

    private static function field(mixed $item, string $key): mixed {
        return $item is KeyedContainer<_, _> ? ($item[$key] ?? null) : null;
    }

    // Sorts dicts by key, recursively.
    protected static function ensureSorted(mixed $value): mixed {
        if ($value is vec<_>)
            return Vec\map($value, $v ==> self::ensureSorted($v));
        if ($value is KeyedContainer<_, _>)
            return Dict\sort_by_key(
                Dict\map($value, $v ==> self::ensureSorted($v)),
            );
        return $value;
    }

    // PHP's gettype(), lowercased, with Hack arrays as "array".
    private static function typeName(mixed $value): string {
        if ($value is Container<_>) return 'array';
        return Str\lowercase(\gettype($value) as string);
    }

    // PHP's string conversion for messages.
    private static function stringify(mixed $value): string {
        if ($value is null) return '';
        if ($value is bool) return $value ? '1' : '';
        if ($value is arraykey || $value is float) return (string)$value;
        return 'Array';
    }
}
