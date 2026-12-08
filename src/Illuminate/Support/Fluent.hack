namespace Illuminate\Support;

use namespace HH\Lib\C;
use type Illuminate\Support\Traits\DataKeys;
use type Hacklar\DataPath;

final class Fluent
    implements \JsonSerializable, \HackCompat\Support\InteractsWithData {
    use \Illuminate\Support\Traits\Conditionable;

    use \Illuminate\Support\Traits\InteractsWithData;

    private dict<arraykey, mixed> $attributes;

    public function __construct(
        KeyedTraversable<arraykey, mixed> $attributes = dict[],
    ) {
        $this->attributes = dict($attributes);
    }

    public static function make(
        KeyedTraversable<arraykey, mixed> $attributes = dict[],
    ): Fluent {
        return new Fluent($attributes);
    }

    public function get(?arraykey $key = null, mixed $default = null): mixed {
        return $key is null
            ? $this->attributes
            : DataPath::get($this->attributes, $key, $default);
    }

    public function set(arraykey $key, mixed $value): this {
        if ($key is int) {
            $this->attributes[$key] = $value;
        } else {
            $attributes = $this->attributes;
            self::writeInputPath(inout $attributes, $key, $value);
            $this->attributes = $attributes;
        }
        return $this;
    }

    public function fill(KeyedTraversable<arraykey, mixed> $attributes): this {
        foreach ($attributes as $key => $value)
            $this->attributes[$key] = $value;
        return $this;
    }

    public function value(arraykey $key, mixed $default = null): mixed {
        return C\contains_key($this->attributes, $key)
            ? $this->attributes[$key]
            : DataPath::defaultValue($default);
    }

    public function scope(arraykey $key, mixed $default = null): Fluent {
        $value = $this->get($key, $default);
        if ($value is dict<_, _> || $value is vec<_>) return new Fluent($value);
        return new Fluent($value is null ? dict[] : dict[0 => $value]);
    }

    <<__Override>>
    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        return $keys is null || $keys === vec[]
            ? $this->attributes
            : self::selectInputPaths($this->attributes, $keys, $more);
    }

    <<__Override>>
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $this->get($key, $default);
    }

    public function getAttributes()[]: dict<arraykey, mixed> {
        return $this->attributes;
    }

    public function toArray(): dict<arraykey, mixed> {
        return $this->getAttributes();
    }

    public function jsonSerialize(): KeyedContainer<arraykey, mixed> {
        $attributes = $this->toArray();
        return \HH\is_list_like($attributes) ? vec($attributes) : $attributes;
    }

    public function toJson(int $options = 0): string {
        return \json_encode($this->jsonSerialize(), $options) as string;
    }

    public function toPrettyJson(int $options = 0): string {
        return $this->toJson(\JSON_PRETTY_PRINT | $options);
    }

    public function isEmpty(): bool {
        return C\is_empty($this->attributes);
    }

    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    public function offsetExists(arraykey $offset): bool {
        return ($this->attributes[$offset] ?? null) is nonnull;
    }

    public function offsetGet(arraykey $offset): mixed {
        return $this->value($offset);
    }

    // Laravel's $fluent[] = $value appends; here the key is required.
    public function offsetSet(arraykey $offset, mixed $value): void {
        $this->attributes[$offset] = $value;
    }

    public function offsetUnset(arraykey $offset): void {
        unset($this->attributes[$offset]);
    }

    public function getIterator(): \HH\KeyedIterator<arraykey, mixed> {
        foreach ($this->attributes as $key => $value)
            yield $key => $value;
    }

    // InteractsWithData's isBackedEnum, declared here rather than on the
    // trait, as a method added to that trait sends Hakana into a stack
    // overflow. Every Hack enum has a base type, so any enum's name
    // qualifies.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function isBackedEnum(mixed $enumClass): bool {
        return $enumClass is string && \enum_exists($enumClass);
    }
}
