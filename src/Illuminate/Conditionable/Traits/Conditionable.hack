namespace Illuminate\Support\Traits;

// Runs the callback when the value is truthy (falsy for unless), otherwise the
// default. Callbacks receive the instance and the value and change the
// instance in place, which is returned. Laravel's Closure values and its
// argumentless higher-order proxy depend on dynamic calls, so pass the
// evaluated value instead.
trait Conditionable {
    public function when(
        mixed $value = null,
        ?(function(this, mixed): mixed) $callback = null,
        ?(function(this, mixed): mixed) $default = null,
    ): this {
        $run = self::truthy($value) ? $callback : $default;
        if ($run is nonnull) $run($this, $value);
        return $this;
    }

    public function unless(
        mixed $value = null,
        ?(function(this, mixed): mixed) $callback = null,
        ?(function(this, mixed): mixed) $default = null,
    ): this {
        $run = self::truthy($value) ? $default : $callback;
        if ($run is nonnull) $run($this, $value);
        return $this;
    }

    // PHP truthiness.
    private static function truthy(mixed $value): bool {
        if ($value is null || $value === false) return false;
        if ($value is int) return $value !== 0;
        if ($value is float) return $value !== 0.0;
        if ($value is string) return $value !== '' && $value !== '0';
        if ($value is Container<_>) return !\HH\Lib\C\is_empty($value);
        return true;
    }
}
