namespace HackCompat\Support;

use type Illuminate\Support\Traits\{
    DataKeys,
    InputBoolDefault,
    InputDateTimezone,
    InputEnumDefault,
    InputFloatDefault,
    InputIntDefault,
    InputStringDefault,
};

// The public API of Illuminate\Support\Traits\InteractsWithData. A Hack
// trait is not a type, so code that accepts any of its users (as Laravel's
// shared TestsInteractsWithDataContract does) takes this interface.
interface InteractsWithData {
    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed>;

    public function exists(DataKeys $key, arraykey ...$more): bool;

    public function has(DataKeys $key, arraykey ...$more): bool;

    public function missing(DataKeys $key, arraykey ...$more): bool;

    public function hasAny(DataKeys $keys, arraykey ...$more): bool;

    public function filled(DataKeys $key, arraykey ...$more): bool;

    public function isNotFilled(DataKeys $key, arraykey ...$more): bool;

    public function anyFilled(DataKeys $keys, arraykey ...$more): bool;

    public function whenHas<T super this>(
        arraykey $key,
        (function(mixed): ?T) $callback,
        ?(function(): T) $default = null,
    ): T;

    public function whenFilled<T super this>(
        arraykey $key,
        (function(mixed): ?T) $callback,
        ?(function(): T) $default = null,
    ): T;

    public function whenMissing<T super this>(
        arraykey $key,
        (function(null): ?T) $callback,
        ?(function(): T) $default = null,
    ): T;

    public function whenEnum<TEnum as arraykey, T super this>(
        arraykey $key,
        enum<TEnum> $enumClass,
        (function(TEnum): ?T) $callback,
        ?(function(): T) $default = null,
    ): T;

    public function uuid(arraykey $key): ?string;

    public function ulid(arraykey $key): ?string;

    public function interval(
        arraykey $key,
        ?string $unit = null,
    ): ?\DateInterval;

    public function str(
        arraykey $key,
        ?InputStringDefault $default = null,
        bool $strict = false,
    ): \Illuminate\Support\Stringable;

    public function string(
        arraykey $key,
        ?InputStringDefault $default = null,
        bool $strict = false,
    ): \Illuminate\Support\Stringable;

    public function boolean(
        ?arraykey $key = null,
        ?InputBoolDefault $default = false,
        bool $strict = false,
    ): ?bool;

    public function integer(
        arraykey $key,
        ?InputIntDefault $default = 0,
        bool $strict = false,
    ): ?int;

    public function float(
        arraykey $key,
        ?InputFloatDefault $default = 0.0,
        bool $strict = false,
    ): ?float;

    public function clamp(
        arraykey $key,
        num $min,
        num $max,
        num $default = 0,
    ): num;

    public function date(
        arraykey $key,
        ?string $format = null,
        ?InputDateTimezone $tz = null,
    ): ?\DateTimeImmutable;

    public function enum<T as arraykey>(
        arraykey $key,
        enum<T> $enumClass,
        ?InputEnumDefault<T> $default = null,
    ): ?T;

    public function enums<T as arraykey>(
        arraykey $key,
        enum<T> $enumClass,
    ): dict<arraykey, T>;

    public function array(?DataKeys $key = null): dict<arraykey, mixed>;

    public function collect(
        ?DataKeys $key = null,
    ): \Illuminate\Support\Collection<arraykey, mixed>;

    public function only(
        DataKeys $keys,
        arraykey ...$more
    ): dict<arraykey, mixed>;

    public function except(
        DataKeys $keys,
        arraykey ...$more
    ): dict<arraykey, mixed>;
}
