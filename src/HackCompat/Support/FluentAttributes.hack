namespace HackCompat\Support;

use namespace HH\Lib\{C, Dict};
use type Illuminate\Support\Traits\DataKeys;
use type Hacklar\DataPath;

/**
 * Illuminate\Support\Fluent's attribute API for classes whose attributes are
 * typed properties, such as the schema column, index and foreign key
 * definitions. Laravel's are Fluent subclasses; Fluent is final here and
 * stores an untyped dict, so a definition instead reports the attributes it
 * has set (typedAttributes) and assigns one by name (setTypedAttribute).
 * Attributes a class does not declare are kept as Fluent keeps them, so
 * set('anything', ...) still round-trips. The magic accessors and Laravel's
 * $definition[] = $value append are left out.
 */
trait FluentAttributes implements InteractsWithData {
    use \Illuminate\Support\Traits\InteractsWithData;
    use \Illuminate\Support\Traits\Conditionable;

    private dict<arraykey, mixed> $fluentAttributes = dict[];

    // The typed attributes that hold a value, keyed by Laravel's attribute
    // name. Unset modifiers (null, false or empty) are left out, as they are
    // absent from a Laravel Fluent until called.
    abstract protected function typedAttributes()[]: dict<string, mixed>;

    // Assigns a typed attribute by name, or returns false when the class
    // declares no such attribute. A null value resets it to its default.
    abstract protected function setTypedAttribute(
        string $key,
        mixed $value,
    ): bool;

    // Drops the attributes that hold no value: null and empty containers.
    protected static function presentAttributes(
        dict<string, mixed> $attributes,
    )[]: dict<string, mixed> {
        return Dict\filter(
            $attributes,
            $value ==> $value is nonnull &&
                !($value is Container<_> && C\is_empty($value)),
        );
    }

    public function getAttributes()[]: dict<arraykey, mixed> {
        return Dict\merge($this->typedAttributes(), $this->fluentAttributes);
    }

    public function get(?arraykey $key = null, mixed $default = null): mixed {
        $attributes = $this->getAttributes();
        return $key is null
            ? $attributes
            : DataPath::get($attributes, $key, $default);
    }

    public function set(arraykey $key, mixed $value): this {
        if ($key is string && $this->setTypedAttribute($key, $value))
            return $this;
        if ($key is int) {
            $this->fluentAttributes[$key] = $value;
        } else {
            $attributes = $this->fluentAttributes;
            self::writeInputPath(inout $attributes, $key, $value);
            $this->fluentAttributes = $attributes;
        }
        return $this;
    }

    public function fill(KeyedTraversable<arraykey, mixed> $attributes): this {
        foreach ($attributes as $key => $value)
            $this->offsetSet($key, $value);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function value(arraykey $key, mixed $default = null): mixed {
        $attributes = $this->getAttributes();
        return C\contains_key($attributes, $key)
            ? $attributes[$key]
            : DataPath::defaultValue($default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function scope(
        arraykey $key,
        mixed $default = null,
    ): \Illuminate\Support\Fluent {
        $value = $this->get($key, $default);
        if ($value is dict<_, _> || $value is vec<_>)
            return new \Illuminate\Support\Fluent($value);
        return new \Illuminate\Support\Fluent(
            $value is null ? dict[] : dict[0 => $value],
        );
    }

    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        $attributes = $this->getAttributes();
        return $keys is null || $keys === vec[]
            ? $attributes
            : self::selectInputPaths($attributes, $keys, $more);
    }

    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $this->get($key, $default);
    }

    public function toArray(): dict<arraykey, mixed> {
        return $this->getAttributes();
    }

    public function jsonSerialize(): KeyedContainer<arraykey, mixed> {
        return $this->toArray();
    }

    public function toJson(int $options = 0): string {
        return \json_encode($this->jsonSerialize(), $options) as string;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toPrettyJson(int $options = 0): string {
        return $this->toJson(\JSON_PRETTY_PRINT | $options);
    }

    public function isEmpty(): bool {
        return C\is_empty($this->getAttributes());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    public function offsetExists(arraykey $offset): bool {
        return ($this->getAttributes()[$offset] ?? null) is nonnull;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetGet(arraykey $offset): mixed {
        return $this->value($offset);
    }

    public function offsetSet(arraykey $offset, mixed $value): void {
        $this->set($offset, $value);
    }

    public function offsetUnset(arraykey $offset): void {
        if ($offset is string && $this->setTypedAttribute($offset, null))
            return;
        unset($this->fluentAttributes[$offset]);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getIterator(): \HH\KeyedIterator<arraykey, mixed> {
        foreach ($this->getAttributes() as $key => $value)
            yield $key => $value;
    }

    // InteractsWithData's isBackedEnum, declared here as on Fluent. Every
    // Hack enum has a base type, so any enum's name qualifies.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isBackedEnum(mixed $enumClass): bool {
        return $enumClass is string && \enum_exists($enumClass);
    }
}
