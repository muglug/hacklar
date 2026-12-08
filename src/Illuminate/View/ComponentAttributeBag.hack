namespace Illuminate\View;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Hacklar\DataPath;
use type HackCompat\View\AttributeData;
use type Illuminate\Contracts\Support\{Arrayable, Htmlable};
use type Illuminate\Support\{
    CssList,
    HtmlString,
    Str as Strings,
    StringOrIterable,
};
use type Illuminate\Support\Traits\{
    DataKeys,
    InputBoolDefault,
    InputDateTimezone,
    InputEnumDefault,
    InputFloatDefault,
    InputIntDefault,
    InputStringDefault,
};
use function HackCompat\View\{e, string_value};

/**
 * Laravel's ComponentAttributeBag. Hack differences:
 * - ArrayAccess is the plain offset*() methods, and Laravel's __invoke()
 *   is invoke(), since Hack cannot call an object.
 * - Laravel's bag uses InteractsWithData and overrides only() and
 *   except() to return bags. Hack overrides must keep the trait's dict
 *   return type, so the bag delegates the trait's other methods to
 *   HackCompat\View\AttributeData (which reads keys exactly, as get()
 *   does) and keeps Laravel's bag-returning only() and except().
 * - getIterator() iterates the values; use all() for the keys.
 * - Values convert to strings as PHP's casts do (HackCompat\View\
 *   string_value()). Macros are not ported.
 */
final class ComponentAttributeBag
    implements
        Arrayable<string, mixed>,
        \IteratorAggregate<mixed>,
        \JsonSerializable,
        Htmlable,
        \StringishObject {
    use \Illuminate\Support\Traits\Conditionable;

    // The raw array of attributes.
    protected dict<string, mixed> $attributes = dict[];

    // Create a new component attribute bag instance.
    public function __construct(dict<string, mixed> $attributes = dict[]) {
        $this->setAttributes($attributes);
    }

    // Get all of the attribute values.
    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        if ($keys is null) {
            return $this->attributes;
        }

        return $this
            ->only($keys is vec<_> ? $keys : Vec\concat(vec[$keys], $more))
            ->toArray();
    }

    // Get the first attribute's value.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function first(mixed $default = null): mixed {
        return C\first($this->attributes) ?? DataPath::defaultValue($default);
    }

    // Get a given attribute from the attribute array.
    public function get(arraykey $key, mixed $default = null): mixed {
        return
            $this->attributes[(string)$key] ?? DataPath::defaultValue($default);
    }

    // Retrieve data from the instance.
    protected function data(
        ?arraykey $key = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        mixed $default = null,
    ): mixed {
        if ($key is null) {
            return $this->attributes;
        }

        return $this->get($key, $default);
    }

    // The InteractsWithData methods, over the attributes.
    private function interactsWithData(): AttributeData {
        return new AttributeData($this->attributes);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function exists(DataKeys $key, arraykey ...$more): bool {
        return $this->interactsWithData()->exists($key, ...$more);
    }

    public function has(DataKeys $key, arraykey ...$more): bool {
        return $this->interactsWithData()->has($key, ...$more);
    }

    public function missing(DataKeys $key, arraykey ...$more): bool {
        return $this->interactsWithData()->missing($key, ...$more);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasAny(DataKeys $keys, arraykey ...$more): bool {
        return $this->interactsWithData()->hasAny($keys, ...$more);
    }

    public function filled(DataKeys $key, arraykey ...$more): bool {
        return $this->interactsWithData()->filled($key, ...$more);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotFilled(DataKeys $key, arraykey ...$more): bool {
        return $this->interactsWithData()->isNotFilled($key, ...$more);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function anyFilled(DataKeys $keys, arraykey ...$more): bool {
        return $this->interactsWithData()->anyFilled($keys, ...$more);
    }

    // Runs the callback with the value when the key is present, otherwise
    // the default; a truthy callback result replaces the bag.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenHas<T super this>(
        arraykey $key,
        (function(mixed): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        if ($this->has($key))
            return self::resultOrThis($callback($this->data($key)), $this);
        return $default is nonnull ? $default() : $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenFilled<T super this>(
        arraykey $key,
        (function(mixed): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        if ($this->filled($key))
            return self::resultOrThis($callback($this->data($key)), $this);
        return $default is nonnull ? $default() : $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenMissing<T super this>(
        arraykey $key,
        (function(null): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        if ($this->missing($key))
            return self::resultOrThis($callback(null), $this);
        return $default is nonnull ? $default() : $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenEnum<TEnum as arraykey, T super this>(
        arraykey $key,
        enum<TEnum> $enumClass,
        (function(TEnum): ?T) $callback,
        ?(function(): T) $default = null,
    ): T {
        /* HAKANA_IGNORE[PossiblyInvalidArgument] Hakana widens enum<T> to class<T>; hh checks the call. */
        $value = $this->filled($key) ? $this->enum<TEnum>($key, $enumClass) : null;
        if ($value is nonnull)
            return self::resultOrThis($callback($value), $this);
        return $default is nonnull ? $default() : $this;
    }

    private static function resultOrThis<T>(?T $result, T $instance): T {
        return $result is nonnull && \HH\legacy_is_truthy($result)
            ? $result
            : $instance;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function uuid(arraykey $key): ?string {
        return $this->interactsWithData()->uuid($key);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ulid(arraykey $key): ?string {
        return $this->interactsWithData()->ulid($key);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function interval(
        arraykey $key,
        ?string $unit = null,
    ): ?\DateInterval {
        return $this->interactsWithData()->interval($key, $unit);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function str(
        arraykey $key,
        ?InputStringDefault $default = null,
        bool $strict = false,
    ): string {
        return $this->interactsWithData()->str($key, $default, $strict);
    }

    public function string(
        arraykey $key,
        ?InputStringDefault $default = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $strict = false,
    ): string {
        return $this->interactsWithData()->string($key, $default, $strict);
    }

    public function boolean(
        ?arraykey $key = null,
        ?InputBoolDefault $default = false,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $strict = false,
    ): ?bool {
        return $this->interactsWithData()->boolean($key, $default, $strict);
    }

    public function integer(
        arraykey $key,
        ?InputIntDefault $default = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $strict = false,
    ): ?int {
        return $this->interactsWithData()->integer($key, $default, $strict);
    }

    public function float(
        arraykey $key,
        ?InputFloatDefault $default = 0.0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $strict = false,
    ): ?float {
        return $this->interactsWithData()->float($key, $default, $strict);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function clamp(
        arraykey $key,
        num $min,
        num $max,
        num $default = 0,
    ): num {
        return $this->interactsWithData()->clamp($key, $min, $max, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function date(
        arraykey $key,
        ?string $format = null,
        ?InputDateTimezone $tz = null,
    ): ?\DateTimeImmutable {
        return $this->interactsWithData()->date($key, $format, $tz);
    }

    public function enum<T as arraykey>(
        arraykey $key,
        enum<T> $enumClass,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?InputEnumDefault<T> $default = null,
    ): ?T {
        /* HAKANA_IGNORE[PossiblyInvalidArgument] Hakana widens enum<T> to class<T>; hh checks the call. */
        return $this->interactsWithData()->enum<T>($key, $enumClass, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function enums<T as arraykey>(
        arraykey $key,
        enum<T> $enumClass,
    ): dict<arraykey, T> {
        /* HAKANA_IGNORE[PossiblyInvalidArgument] Hakana widens enum<T> to class<T>; hh checks the call. */
        return $this->interactsWithData()->enums<T>($key, $enumClass);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function array(?DataKeys $key = null): dict<arraykey, mixed> {
        return $this->interactsWithData()->array($key);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function collect(
        ?DataKeys $key = null,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        return $this->interactsWithData()->collect($key);
    }

    // Only include the given attribute from the attribute array.
    public function only(?DataKeys $keys): ComponentAttributeBag {
        $values = $keys is null
            ? $this->attributes
            : Dict\filter_keys(
                $this->attributes,
                $key ==> C\contains(self::keyNames($keys), $key),
            );

        return new ComponentAttributeBag($values);
    }

    // Exclude the given attribute from the attribute array.
    public function except(?DataKeys $keys): ComponentAttributeBag {
        $values = $keys is null
            ? $this->attributes
            : Dict\filter_keys(
                $this->attributes,
                $key ==> !C\contains(self::keyNames($keys), $key),
            );

        return new ComponentAttributeBag($values);
    }

    private static function keyNames(DataKeys $keys): vec<string> {
        return Vec\map(
            $keys is vec<_> ? $keys : vec[$keys],
            $key ==> (string)$key,
        );
    }

    // Filter the attributes, returning a bag of attributes that pass the
    // filter.
    public function filter(
        (function(mixed, string): bool) $callback,
    ): ComponentAttributeBag {
        return new ComponentAttributeBag(
            Dict\filter_with_key(
                $this->attributes,
                ($key, $value) ==> $callback($value, $key),
            ),
        );
    }

    // Return a bag of attributes that have keys starting with the given
    // value / pattern.
    public function whereStartsWith(
        StringOrIterable $needles,
    ): ComponentAttributeBag {
        return $this->filter(
            ($_value, $key) ==> Strings::startsWith($key, $needles),
        );
    }

    // Return a bag of attributes with keys that do not start with the
    // given value / pattern.
    public function whereDoesntStartWith(
        StringOrIterable $needles,
    ): ComponentAttributeBag {
        return $this->filter(
            ($_value, $key) ==> !Strings::startsWith($key, $needles),
        );
    }

    // Return a bag of attributes that have keys starting with the given
    // value / pattern.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function thatStartWith(
        StringOrIterable $needles,
    ): ComponentAttributeBag {
        return $this->whereStartsWith($needles);
    }

    // Only include the given attribute from the attribute array.
    public function onlyProps(
        KeyedContainer<arraykey, mixed> $keys,
    ): ComponentAttributeBag {
        return $this->only(self::extractPropNames($keys));
    }

    // Exclude the given attribute from the attribute array.
    public function exceptProps(
        KeyedContainer<arraykey, mixed> $keys,
    ): ComponentAttributeBag {
        return $this->except(self::extractPropNames($keys));
    }

    // Conditionally merge classes into the attribute bag.
    public function class(CssList $classList): ComponentAttributeBag {
        return $this->merge(dict[
            'class' => \Illuminate\Support\Arr::toCssClasses($classList),
        ]);
    }

    // Conditionally merge styles into the attribute bag.
    public function style(CssList $styleList): ComponentAttributeBag {
        return $this->merge(dict[
            'style' => \Illuminate\Support\Arr::toCssStyles($styleList),
        ]);
    }

    // Merge additional attributes / values into the attribute bag.
    public function merge(
        dict<string, mixed> $attributeDefaults = dict[],
        bool $escape = true,
    ): ComponentAttributeBag {
        $attributeDefaults = Dict\map(
            $attributeDefaults,
            $value ==> {
                if ($value is AppendableAttributeValue) {
                    return $value;
                }

                return $this->shouldEscapeAttributeValue($escape, $value)
                    ? e($value)
                    : $value;
            },
        );

        list($appendableAttributes, $nonAppendableAttributes) =
            Dict\partition_with_key(
                $this->attributes,
                ($key, $_value) ==> $key === 'class' ||
                    $key === 'style' ||
                    (
                        ($attributeDefaults[$key] ?? null)
                            is AppendableAttributeValue
                    ),
            );

        $attributes = dict[];
        foreach ($appendableAttributes as $key => $value) {
            $defaultsValue = ($attributeDefaults[$key] ?? null)
                is AppendableAttributeValue
                ? $this->resolveAppendableAttributeDefault(
                    $attributeDefaults,
                    $key,
                    $escape,
                )
                : ($attributeDefaults[$key] ?? '');

            if ($key === 'style') {
                $value = Strings::finish(string_value($value), ';');

                if ($defaultsValue is string && $defaultsValue !== '') {
                    $defaultsValue = Strings::finish($defaultsValue, ';');
                }
            }

            $attributes[$key] = self::joinUnique(vec[$defaultsValue, $value]);
        }
        foreach ($nonAppendableAttributes as $key => $value)
            $attributes[$key] = $value;

        foreach ($attributeDefaults as $key => $value) {
            if ($value is AppendableAttributeValue) {
                $attributeDefaults[$key] =
                    $this->resolveAppendableAttributeDefault(
                        $attributeDefaults,
                        $key,
                        $escape,
                    );
            }
        }

        return new ComponentAttributeBag(
            Dict\merge($attributeDefaults, $attributes),
        );
    }

    // PHP's implode(' ', array_unique(array_filter($values))).
    private static function joinUnique(vec<mixed> $values): string {
        $parts = vec[];
        foreach ($values as $value) {
            if (
                $value is null ||
                $value === false ||
                $value === 0 ||
                $value === 0.0 ||
                $value === '' ||
                $value === '0'
            )
                continue;
            $part = string_value($value);
            if (!C\contains($parts, $part)) $parts[] = $part;
        }
        return Str\join($parts, ' ');
    }

    // Determine if the specific attribute value should be escaped.
    protected function shouldEscapeAttributeValue(
        bool $escape,
        mixed $value,
    ): bool {
        if (!$escape) {
            return false;
        }

        if ($value is null || $value is bool) {
            return false;
        }

        if ($value is Htmlable) {
            return false;
        }

        return true;
    }

    // Create a new appendable attribute value.
    public function prepends(mixed $value): AppendableAttributeValue {
        return new AppendableAttributeValue($value);
    }

    // Resolve an appendable attribute value default value.
    protected function resolveAppendableAttributeDefault(
        dict<string, mixed> $attributeDefaults,
        string $key,
        bool $escape,
    ): mixed {
        $default = $attributeDefaults[$key];
        $value =
            $default is AppendableAttributeValue ? $default->value : $default;
        if ($this->shouldEscapeAttributeValue($escape, $value)) {
            $value = e($value);
        }

        return $value;
    }

    // Determine if the attribute bag is empty.
    public function isEmpty(): bool {
        return Str\trim($this->__toString()) === '';
    }

    // Determine if the attribute bag is not empty.
    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    // Get all of the raw attributes.
    public function getAttributes(): dict<string, mixed> {
        return $this->attributes;
    }

    // Set the underlying attributes.
    public function setAttributes(dict<string, mixed> $attributes): void {
        $parentBag = $attributes['attributes'] ?? null;
        if ($parentBag is ComponentAttributeBag) {
            unset($attributes['attributes']);

            $attributes = $parentBag->merge($attributes, false)
                ->getAttributes();
        }

        $this->attributes = $attributes;
    }

    // Extract "prop" names from given keys.
    public static function extractPropNames(
        KeyedContainer<arraykey, mixed> $keys,
    ): vec<string> {
        $props = vec[];

        foreach ($keys as $key => $default) {
            $key = $key is int ? string_value($default) : $key;

            $props[] = $key;
            $props[] = Strings::kebab($key);
        }

        return $props;
    }

    // Get content as a string of HTML.
    public function toHtml(): string {
        return $this->__toString();
    }

    // Merge additional attributes / values into the attribute bag:
    // Laravel's __invoke(), which Hack cannot call.
    public function invoke(
        dict<string, mixed> $attributeDefaults = dict[],
    ): HtmlString {
        return new HtmlString($this->merge($attributeDefaults)->__toString());
    }

    // Determine if the given offset exists.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetExists(string $offset): bool {
        return ($this->attributes[$offset] ?? null) is nonnull;
    }

    // Get the value at the given offset.
    public function offsetGet(string $offset): mixed {
        return $this->get($offset);
    }

    // Set the value at a given offset.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetSet(string $offset, mixed $value): void {
        $this->attributes[$offset] = $value;
    }

    // Remove the value at the given offset.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetUnset(string $offset): void {
        unset($this->attributes[$offset]);
    }

    // Get an iterator for the items.
    public function getIterator(): \ArrayIterator<mixed> {
        return new \ArrayIterator($this->attributes);
    }

    // Convert the object into a JSON serializable form.
    public function jsonSerialize(): mixed {
        return $this->attributes;
    }

    // Convert the object into an array.
    public function toArray(): dict<string, mixed> {
        return $this->attributes;
    }

    // Implode the attributes into a single HTML ready string.
    public function __toString(): string {
        $string = '';

        foreach ($this->attributes as $key => $value) {
            if ($value === false || $value is null) {
                continue;
            }

            if ($value === true) {
                $value = $key === 'x-data' || Str\starts_with($key, 'wire:')
                    ? ''
                    : $key;
            }

            $string .= ' '.
                $key.
                '="'.
                Str\replace(Str\trim(string_value($value)), '"', '\\"').
                '"';
        }

        return Str\trim($string);
    }
}
