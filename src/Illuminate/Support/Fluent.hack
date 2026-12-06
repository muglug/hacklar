namespace Illuminate\Support;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Support\Traits\DataKeys;
use type Lara\DataPath;

final class Fluent implements \JsonSerializable {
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
        if ($keys is null || $keys === vec[]) return $this->attributes;
        $selected = dict[];
        foreach (
            $keys is vec<_> ? $keys : Vec\concat(vec[$keys], $more) as $key
        ) {
            $value = self::readInputPath($this->attributes, $key, null);
            if ($key is int) {
                $selected[$key] = $value;
            } else {
                self::writeInputPath(inout $selected, $key, $value);
            }
        }
        return $selected;
    }

    <<__Override>>
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $this->get($key, $default);
    }

    public function getAttributes(): dict<arraykey, mixed> {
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
}
