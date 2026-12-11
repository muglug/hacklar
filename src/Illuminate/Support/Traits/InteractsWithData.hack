namespace Illuminate\Support\Traits;

use namespace HH\Lib\{C, Legacy_FIXME, Math, Regex, Str, Vec};
use type Illuminate\Contracts\Support\Arrayable;
use type Hacklar\DataPath;

case type DataKeys = arraykey | vec<arraykey>;
case type InputDateTimezone = string | \DateTimeZone;
case type InputEnumDefault<T as arraykey> = T | (function(): ?T);
case type InputStringDefault = string | (function(): ?string);
case type InputBoolDefault = bool | (function(): ?bool);
case type InputIntDefault = int | (function(): ?int);
case type InputFloatDefault = float | (function(): ?float);

trait InteractsWithData {
    abstract public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed>;

    abstract protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed;

    public function exists(DataKeys $key, arraykey ...$more): bool {
        return $this->has($key, ...$more);
    }

    public function has(DataKeys $key, arraykey ...$more): bool {
        $input = $this->all();
        $missing = new \stdClass();
        return C\every(
            self::keyList($key, $more),
            $path ==> self::readInputPath($input, $path, $missing) !== $missing,
        );
    }

    public function missing(DataKeys $key, arraykey ...$more): bool {
        return !$this->has($key, ...$more);
    }

    public function hasAny(DataKeys $keys, arraykey ...$more): bool {
        $input = $this->all();
        $missing = new \stdClass();
        return C\any(
            self::keyList($keys, $more),
            $path ==> self::readInputPath($input, $path, $missing) !== $missing,
        );
    }

    public function filled(DataKeys $key, arraykey ...$more): bool {
        return C\every(
            self::keyList($key, $more),
            $path ==> !$this->isEmptyString($path),
        );
    }

    public function isNotFilled(DataKeys $key, arraykey ...$more): bool {
        return C\every(
            self::keyList($key, $more),
            $path ==> $this->isEmptyString($path),
        );
    }

    public function anyFilled(DataKeys $keys, arraykey ...$more): bool {
        return C\any(
            self::keyList($keys, $more),
            $path ==> !$this->isEmptyString($path),
        );
    }

    // Runs the callback with the value when the key is present, otherwise
    // the default. A truthy callback result is returned in place of the
    // instance, and the default's result is returned as it is.
    public function whenHas<T super this>(
        arraykey $key,
        (function(mixed): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        if ($this->has($key))
            return self::resultOrThis($callback($this->data($key)), $this);
        return $default is nonnull ? $default() : $this;
    }

    public function whenFilled<T super this>(
        arraykey $key,
        (function(mixed): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        if ($this->filled($key))
            return self::resultOrThis($callback($this->data($key)), $this);
        return $default is nonnull ? $default() : $this;
    }

    // The callback receives the missing key's value, which is null.
    public function whenMissing<T super this>(
        arraykey $key,
        (function(null): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        if ($this->missing($key))
            return self::resultOrThis($callback(null), $this);
        return $default is nonnull ? $default() : $this;
    }

    // Runs the callback with the enum case the key holds, otherwise the
    // default.
    public function whenEnum<TEnum as arraykey, T super this>(
        arraykey $key,
        enum<TEnum> $enumClass,
        (function(TEnum): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        $value =
            $this->filled($key) ? $this->enum<TEnum>($key, $enumClass) : null;
        if ($value is nonnull)
            return self::resultOrThis($callback($value), $this);
        return $default is nonnull ? $default() : $this;
    }

    // The callback's result when PHP would treat it as true, otherwise the
    // instance.
    private static function resultOrThis<T>(?T $result, T $instance): T {
        return $result is nonnull && \HH\legacy_is_truthy($result)
            ? $result
            : $instance;
    }

    // The value as a lowercase UUID string, or null when not filled.
    public function uuid(arraykey $key): ?string {
        if ($this->isNotFilled($key)) return null;
        $value = Str\lowercase((string)$this->data($key));
        if (
            !Regex\matches(
                $value,
                re'/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/D',
            )
        )
            throw new \InvalidArgumentException('Invalid UUID input.');
        return $value;
    }

    // The value as an uppercase ULID string, or null when not filled.
    public function ulid(arraykey $key): ?string {
        if ($this->isNotFilled($key)) return null;
        $value = Str\uppercase((string)$this->data($key));
        if (!Regex\matches($value, re'/^[0-7][0-9A-HJKMNP-TV-Z]{25}$/D'))
            throw new \InvalidArgumentException('Invalid ULID input.');
        return $value;
    }

    // The value as an interval: an ISO 8601 duration or relative phrase
    // such as "2 hours", or a number of the given unit (microsecond up to
    // millennium). A fractional number carries into the next smaller unit
    // as Carbon's fromString does: 1.5 hours is 1 hour 30 minutes. HHVM's
    // DateInterval stops at seconds, so sub-second amounts are dropped.
    public function interval(
        arraykey $key,
        ?string $unit = null,
    ): ?\DateInterval {
        if ($this->isNotFilled($key)) return null;
        if ($unit is nonnull)
            return self::intervalOfUnit(
                (float)Str\trim((string)$this->data($key)),
                $unit,
            );
        $value = Str\trim((string)$this->data($key));
        if (Str\starts_with($value, 'P')) {
            try {
                return new \DateInterval($value);
            } catch (\Exception $error) {
                throw new \InvalidArgumentException(
                    'Invalid interval input.',
                    0,
                    $error,
                );
            }
        }
        $interval = \DateInterval::createFromDateString($value);
        // Despite its declared type it returns false on unparsable input.
        $parsed = self::intervalOrNull($interval);
        if ($parsed is null)
            throw new \InvalidArgumentException('Invalid interval input.');
        return $parsed;
    }

    private static function intervalOfUnit(
        float $amount,
        string $unit,
    ): \DateInterval {
        $name = Regex\replace(Str\lowercase($unit), re'/s$/', '');
        $name = $name === 'millennia' ? 'millennium' : $name;
        $name = $name === 'centurie' ? 'century' : $name;
        // The field each unit fills, how many of it one unit is, and where
        // and how far a fraction carries.
        $units = dict[
            'millennium' => tuple('y', 1000, null, 0),
            'century' => tuple('y', 100, null, 0),
            'decade' => tuple('y', 10, null, 0),
            'year' => tuple('y', 1, null, 0),
            'quarter' => tuple('m', 3, null, 0),
            'month' => tuple('m', 1, null, 0),
            'week' => tuple('d', 7, 'hour', 24 * 7),
            'day' => tuple('d', 1, 'hour', 24),
            'hour' => tuple('h', 1, 'minute', 60),
            'minute' => tuple('i', 1, 'second', 60),
            'second' => tuple('s', 1, 'microsecond', 1000000),
            'millisecond' => tuple('f', 1000, 'microsecond', 1000),
            'microsecond' => tuple('f', 1, null, 0),
        ];
        if (!C\contains_key($units, $name))
            throw new \InvalidArgumentException('Invalid interval input.');
        $amount = Math\round($amount, 10);
        $fields =
            dict['y' => 0, 'm' => 0, 'd' => 0, 'h' => 0, 'i' => 0, 's' => 0];
        while (true) {
            list($field, $scale, $next, $carry) = $units[$name];
            // HHVM's DateInterval has no microseconds field.
            if ($field === 'f') break;
            $whole = (int)$amount;
            $fraction = Math\round($amount - $whole, 6);
            if ($fraction === 1.0 || $fraction === -1.0) {
                $whole += (int)$fraction;
                $fraction = 0.0;
            }
            $fields[$field] += $whole * $scale;
            if ($fraction === 0.0 || $next is null) break;
            $amount = $fraction * $carry;
            $name = $next;
        }
        $negative = C\any($fields, $v ==> $v < 0);
        $interval = new \DateInterval('PT0S');
        $interval->y = Math\abs($fields['y']);
        $interval->m = Math\abs($fields['m']);
        $interval->d = Math\abs($fields['d']);
        $interval->h = Math\abs($fields['h']);
        $interval->i = Math\abs($fields['i']);
        $interval->s = Math\abs($fields['s']);
        $interval->invert = $negative ? 1 : 0;
        return $interval;
    }

    private static function intervalOrNull(mixed $value): ?\DateInterval {
        return $value is \DateInterval ? $value : null;
    }

    protected function isEmptyString(arraykey $key): bool {
        $value = $this->data($key);
        return $value is null || ($value is string && Str\trim($value) === '');
    }

    public function str(
        arraykey $key,
        ?InputStringDefault $default = null,
        bool $strict = false,
    ): \Illuminate\Support\Stringable {
        return $this->string($key, $default, $strict);
    }

    public function string(
        arraykey $key,
        ?InputStringDefault $default = null,
        bool $strict = false,
    ): \Illuminate\Support\Stringable {
        return new \Illuminate\Support\Stringable(
            $this->stringValue($key, $default, $strict),
        );
    }

    private function stringValue(
        arraykey $key,
        ?InputStringDefault $default,
        bool $strict,
    ): string {
        $fallback = () ==> $default is null || $default is string
            ? $default ?? ''
            : $default() ?? '';
        $value = $this->data($key, $fallback);
        if ($value is string || $value is num) return (string)$value;
        if ($value is \StringishObject) return $value->__toString();
        if ($strict) return $fallback();
        if ($value is null || $value is bool) return (string)$value;
        throw
            new \InvalidArgumentException('Input cannot be converted to text.');
    }

    // The value as a boolean. In strict mode a blank or unrecognised value
    // gives the default, which may be null or a closure.
    public function boolean(
        ?arraykey $key = null,
        ?InputBoolDefault $default = false,
        bool $strict = false,
    ): ?bool {
        if ($strict) {
            $value = $this->data($key);
            if ($value is null || ($value is string && Str\trim($value) === ''))
                return self::boolDefault($default);
            $parsed = \filter_var(
                $value,
                \FILTER_VALIDATE_BOOLEAN,
                \FILTER_NULL_ON_FAILURE,
            );
            return $parsed is bool ? $parsed : self::boolDefault($default);
        }
        return \filter_var(
            $this->dataOrDefault($key, () ==> self::boolDefault($default)),
            \FILTER_VALIDATE_BOOLEAN,
        ) as bool;
    }

    // The value as an integer. In strict mode a value that is not an integer
    // gives the default, which may be null or a closure.
    public function integer(
        arraykey $key,
        ?InputIntDefault $default = 0,
        bool $strict = false,
    ): ?int {
        $value = $this->dataOrDefault($key, () ==> self::intDefault($default));
        if (
            $strict &&
            (
                $value is bool ||
                \filter_var($value, \FILTER_VALIDATE_INT) === false
            )
        ) return self::intDefault($default);
        return \intval($value);
    }

    // The value as a float. In strict mode a value that is not a number
    // gives the default, which may be null or a closure.
    public function float(
        arraykey $key,
        ?InputFloatDefault $default = 0.0,
        bool $strict = false,
    ): ?float {
        $value =
            $this->dataOrDefault($key, () ==> self::floatDefault($default));
        if (
            $strict &&
            (
                $value is bool ||
                \filter_var($value, \FILTER_VALIDATE_FLOAT) === false
            )
        ) return self::floatDefault($default);
        return \floatval($value);
    }

    // The value at the key, or the resolved default when it is absent.
    private function dataOrDefault(
        ?arraykey $key,
        (function(): mixed) $default,
    ): mixed {
        $missing = new \stdClass();
        $value = $this->data($key, $missing);
        return $value === $missing ? $default() : $value;
    }

    // Laravel's value(): a closure default is called for its result.
    private static function boolDefault(?InputBoolDefault $default): ?bool {
        return $default is null || $default is bool ? $default : $default();
    }

    private static function intDefault(?InputIntDefault $default): ?int {
        return $default is null || $default is int ? $default : $default();
    }

    private static function floatDefault(?InputFloatDefault $default): ?float {
        return $default is null || $default is float ? $default : $default();
    }

    public function clamp(
        arraykey $key,
        num $min,
        num $max,
        num $default = 0,
    ): num {
        $value = $this->data($key, $default);
        $number = $value is num
            ? $value
            : (
                $value is string && \is_numeric($value)
                    ? Legacy_FIXME\cast_for_arithmetic($value) as num
                    : $default
            );
        return Math\minva(Math\maxva($number, $min), $max);
    }

    public function date(
        arraykey $key,
        ?string $format = null,
        ?InputDateTimezone $tz = null,
    ): ?\DateTimeImmutable {
        $value = $this->data($key);
        if ($value is null || ($value is string && Str\trim($value) === '')) {
            return null;
        }
        if ($format is null) {
            if ($value is \DateTimeImmutable) return $value;
            if ($value is \DateTime) {
                return \DateTimeImmutable::createFromMutable($value)
                    as \DateTimeImmutable;
            }
        }
        if (!($value is string || $value is num)) {
            throw new \InvalidArgumentException(
                'A date requires text or a number.',
            );
        }

        try {
            $zone = $tz is string ? new \DateTimeZone($tz) : $tz;
            if ($format is nonnull) {
                // Expand the unescaped ISO 8601 shorthand accepted by Carbon.
                $format = Regex\replace(
                    $format,
                    re'/(?<!\\\\)((?:\\\\{2})*)c/',
                    '$1Y-m-d\\TH:i:sP',
                );
                $date = \DateTimeImmutable::createFromFormat(
                    $format,
                    (string)$value,
                    $zone,
                );
            } else {
                if ($value is string) {
                    $timestamp = Str\starts_with($value, '@')
                        ? Str\slice($value, 1)
                        : $value;
                    if (
                        \is_numeric($timestamp) &&
                        (
                            $timestamp !== $value ||
                            !Regex\matches($value, re'/^[0-9]{1,14}$/D')
                        )
                    ) {
                        $value = Legacy_FIXME\cast_for_arithmetic($timestamp)
                            as num;
                    }
                }
                if ($value is int)
                    return new \DateTimeImmutable('@'.(string)$value);
                if ($value is string)
                    return new \DateTimeImmutable($value, $zone);

                // U.u expects floored seconds followed by positive microseconds.
                $seconds = Math\floor($value);
                $micros = (int)Math\round(($value - $seconds) * 1000000);
                if ($micros === 1000000) {
                    $seconds++;
                    $micros = 0;
                }
                $date = \DateTimeImmutable::createFromFormat(
                    'U.u',
                    Str\format('%.0F.%06d', $seconds, $micros),
                );
            }
        } catch (\Exception $error) {
            throw
                new \InvalidArgumentException('Invalid date input.', 0, $error);
        }
        if ($date is \DateTimeImmutable) return $date;
        throw new \InvalidArgumentException('Invalid date input.');
    }

    public function enum<T as arraykey>(
        arraykey $key,
        enum<T> $enumClass,
        ?InputEnumDefault<T> $default = null,
    ): ?T {
        $value = $this->data($key);
        if (
            $value is arraykey && !($value is string && Str\trim($value) === '')
        ) {
            $parsed = $enumClass::coerce($value);
            if ($parsed is nonnull) {
                /* HAKANA_IGNORE[MixedAnyReturnStatement] Native Hack checks coerce on enum<T>. */
                return $parsed;
            }
        }
        return $default is null || $default is arraykey ? $default : $default();
    }

    public function enums<T as arraykey>(
        arraykey $key,
        enum<T> $enumClass,
    ): dict<arraykey, T> {
        $value = $this->data($key);
        if ($value is null || ($value is string && Str\trim($value) === '')) {
            return dict[];
        }

        $enums = dict[];
        foreach (self::projectDataArray($value) as $index => $item) {
            if (!($item is arraykey)) continue;
            $parsed = $enumClass::coerce($item);
            if ($parsed is nonnull) $enums[$index] = $parsed;
        }
        /* HAKANA_IGNORE[LessSpecificNestedAnyReturnStatement] Native Hack checks coerce on enum<T>. */
        return $enums;
    }

    // Every Hack enum has a base type, so any enum's name qualifies.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isBackedEnum(mixed $enumClass): bool {
        return $enumClass is string && \enum_exists($enumClass);
    }

    public function array(?DataKeys $key = null): dict<arraykey, mixed> {
        return self::projectDataArray($this->dataForProjection($key));
    }

    public function collect(
        ?DataKeys $key = null,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        $value = $this->dataForProjection($key);
        if ($value is resource) {
            throw new \InvalidArgumentException(
                'Items cannot be represented by a scalar value.',
            );
        }
        return
            new \Illuminate\Support\Collection(self::projectDataArray($value));
    }

    private function dataForProjection(?DataKeys $key): mixed {
        return $key is vec<_> ? $this->only($key) : $this->data($key);
    }

    private static function projectDataArray(
        mixed $value,
    ): dict<arraykey, mixed> {
        if ($value is dict<_, _>) return $value;
        if ($value is Arrayable<_, _>) return $value->toArray();
        if ($value is KeyedTraversable<_, _>) {
            $items = dict[];
            foreach ($value as $key => $item) {
                /* HAKANA_IGNORE[RedundantTypeComparison] Native Hack narrows erased iterable keys from mixed. */
                if (!($key is arraykey)) {
                    throw new \InvalidArgumentException(
                        'A data projection requires integer or string keys',
                    );
                }
                $items[$key] = $item;
            }
            return $items;
        }
        if ($value is Traversable<_>) return dict(vec($value));
        if ($value is \JsonSerializable) $value = $value->jsonSerialize();

        if ($value is dict<_, _> || $value is vec<_> || $value is keyset<_>)
            return dict($value);
        if (\is_object($value)) {
            /* HAKANA_IGNORE[PHPStandardLibrary] Match PHP array-cast semantics for object properties. */
            return dict(\HH\object_prop_array($value));
        }
        return $value is null ? dict[] : dict[0 => $value];
    }

    public function only(
        DataKeys $keys,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        return self::onlyInputPaths($this->all(), $keys, $more);
    }

    private static function onlyInputPaths(
        dict<arraykey, mixed> $input,
        DataKeys $keys,
        vec<arraykey> $more,
    ): dict<arraykey, mixed> {
        $missing = new \stdClass();
        $selected = dict[];
        foreach (self::keyList($keys, $more) as $path) {
            $value = DataPath::get($input, $path, $missing);
            if ($value === $missing) continue;
            if ($path is int) {
                $selected[$path] = $value;
            } else {
                self::writeInputPath(inout $selected, $path, $value);
            }
        }
        return $selected;
    }

    public function except(
        DataKeys $keys,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        $input = $this->all();
        foreach (self::keyList($keys, $more) as $path) {
            if (C\contains_key($input, $path)) {
                unset($input[$path]);
            } else if ($path is string) {
                self::removeInputPath(inout $input, $path);
            }
        }
        return $input;
    }

    private static function keyList(
        DataKeys $key,
        vec<arraykey> $more,
    ): vec<arraykey> {
        return $key is vec<_> ? $key : Vec\concat(vec[$key], $more);
    }

    protected static function selectInputPaths(
        dict<arraykey, mixed> $input,
        DataKeys $keys,
        vec<arraykey> $more,
    ): dict<arraykey, mixed> {
        $selected = dict[];
        foreach (self::keyList($keys, $more) as $path) {
            $value = self::readInputPath($input, $path, null);
            if ($path is int) {
                $selected[$path] = $value;
            } else {
                self::writeInputPath(inout $selected, $path, $value);
            }
        }
        return $selected;
    }

    protected static function readInputPath(
        dict<arraykey, mixed> $input,
        arraykey $key,
        mixed $default,
    ): mixed {
        if (C\contains_key($input, $key)) return $input[$key];
        if ($key is int) return $default;
        $value = $input;
        foreach (Str\split($key, '.') as $segment) {
            if (!($value is dict<_, _> || $value is vec<_>)) return $default;
            $index = DataPath::key($value, $segment);
            if (!C\contains_key($value, $index)) return $default;
            $value = \HH\idx($value, $index);
        }
        return $value;
    }

    protected static function writeInputPath(
        inout dict<arraykey, mixed> $input,
        string $path,
        mixed $value,
    ): void {
        $parts = Str\split($path, '.', 2);
        $key = DataPath::key($input, $parts[0]);
        $tail = $parts[1] ?? null;
        if ($tail is null) {
            $input[$key] = $value;
            return;
        }
        $current = $input[$key] ?? null;
        $child = $current is dict<_, _> || $current is vec<_>
            ? dict($current)
            : dict[];
        self::writeInputPath(inout $child, $tail, $value);
        $input[$key] = $current is vec<_> && \HH\is_list_like($child)
            ? vec($child)
            : $child;
    }

    private static function removeInputPath(
        inout dict<arraykey, mixed> $input,
        string $path,
    ): void {
        $parts = Str\split($path, '.', 2);
        $key = DataPath::key($input, $parts[0]);
        $tail = $parts[1] ?? null;
        if ($tail is null) {
            unset($input[$key]);
            return;
        }
        $current = $input[$key] ?? null;
        if (!($current is dict<_, _> || $current is vec<_>)) return;

        $child = dict($current);
        self::removeInputPath(inout $child, $tail);
        $input[$key] = $current is vec<_> && \HH\is_list_like($child)
            ? vec($child)
            : $child;
    }
}
