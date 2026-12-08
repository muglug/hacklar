namespace Illuminate\Testing\Fluent\Concerns;

use namespace HH\Lib\{C, Str};
use type Illuminate\Support\Arr;
use type Illuminate\Testing\Assert as PHPUnit;
use type Illuminate\Testing\Fluent\AssertableJson;

// has()'s second argument: the expected size, or a scope callback.
case type HasLength = int | (function(AssertableJson): mixed);

// The keys of hasAll(), hasAny() and missingAll(): one key, or a list of
// keys (hasAll() also takes keys mapped to their expected sizes).
case type HasKeys = arraykey | KeyedContainer<arraykey, arraykey>;

/**
 * Laravel's Has concern. PHP's TypeError for an unsupported length is a
 * type error here. hasAll(), hasAny() and missingAll() take a list or
 * variadic keys, as func_get_args() allows in PHP.
 */
trait Has {
    abstract protected function dotPath(string $key = ''): string;

    abstract protected function interactsWith(string $key): void;

    abstract protected function prop(?string $key = null): mixed;

    abstract protected function scope(
        string $key,
        (function(AssertableJson): mixed) $callback,
    ): this;

    abstract public function etc(): this;

    abstract public function first(
        (function(AssertableJson): mixed) $callback,
    ): this;

    // Assert that the prop is of the expected size.
    public function count(arraykey $key, ?int $length = null): this {
        if ($length is null) {
            $path = $this->dotPath();
            PHPUnit::assertCount(
                $key as int,
                $this->prop(),
                $path !== ''
                    ? 'Property ['.$path.'] does not have the expected size.'
                    : 'Root level does not have the expected size.',
            );
            return $this;
        }
        PHPUnit::assertCount(
            $length,
            $this->prop((string)$key),
            'Property ['.
            $this->dotPath((string)$key).
            '] does not have the expected size.',
        );
        return $this;
    }

    // Assert that the prop size is between a given minimum and maximum.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function countBetween(int $min, int $max): this {
        $path = $this->dotPath();
        $prop = $this->prop();
        $count = $prop is Container<_> ? C\count($prop) : 0;
        PHPUnit::assertGreaterThanOrEqual(
            $min,
            $count,
            $path !== ''
                ? Str\format(
                    'Property [%s] size is not greater than or equal to [%d].',
                    $path,
                    $min,
                )
                : Str\format(
                    'Root level size is not greater than or equal to [%d].',
                    $min,
                ),
        );
        PHPUnit::assertLessThanOrEqual(
            $max,
            $count,
            $path !== ''
                ? Str\format(
                    'Property [%s] size is not less than or equal to [%d].',
                    $path,
                    $max,
                )
                : Str\format(
                    'Root level size is not less than or equal to [%d].',
                    $max,
                ),
        );
        return $this;
    }

    // Ensure that the given prop exists, optionally of a size or
    // scoped to a callback.
    public function has(
        arraykey $key,
        ?HasLength $length = null,
        ?(function(AssertableJson): mixed) $callback = null,
    ): this {
        $prop = $this->prop();
        if ($key is int && $length is null) return $this->count($key);
        $key = (string)$key;
        PHPUnit::assertTrue(
            Arr::has($prop, $key),
            'Property ['.$this->dotPath($key).'] does not exist.',
        );
        $this->interactsWith($key);
        if ($callback is nonnull) {
            return $this->has(
                $key,
                (AssertableJson $scope) ==> {
                    if ($length is int) $scope->count($length);
                    return $scope->first($callback)->etc();
                },
            );
        }
        if ($length is null) return $this;
        if ($length is int) return $this->count($key, $length);
        return $this->scope($key, $length);
    }

    // Assert that all of the given props exist.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function hasAll(HasKeys $key, arraykey ...$more): this {
        $keys = $key is KeyedContainer<_, _> && C\is_empty($more)
            ? $key
            : self::keyList($key, $more);
        foreach ($keys as $prop => $count) {
            if ($prop is int) {
                $this->has($count);
            } else {
                $this->has($prop, $count as int);
            }
        }
        return $this;
    }

    // Assert that at least one of the given props exists.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasAny(HasKeys $key, arraykey ...$more): this {
        $keys = self::keyList($key, $more);
        PHPUnit::assertTrue(
            Arr::hasAny($this->prop(), $keys),
            'None of properties ['.Str\join($keys, ', ').'] exist.',
        );
        foreach ($keys as $prop)
            $this->interactsWith((string)$prop);
        return $this;
    }

    // Assert that none of the given props exist.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function missingAll(HasKeys $key, arraykey ...$more): this {
        foreach (self::keyList($key, $more) as $prop)
            $this->missing((string)$prop);
        return $this;
    }

    // Assert that the given prop does not exist.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function missing(string $key): this {
        PHPUnit::assertNotTrue(
            Arr::has($this->prop(), $key),
            'Property ['.
            $this->dotPath($key).
            '] was found while it was expected to be missing.',
        );
        return $this;
    }

    private static function keyList(
        HasKeys $key,
        vec<arraykey> $more,
    ): vec<arraykey> {
        $keys = $key is KeyedContainer<_, _> ? vec($key) : vec[$key];
        foreach ($more as $next)
            $keys[] = $next;
        return $keys;
    }
}
