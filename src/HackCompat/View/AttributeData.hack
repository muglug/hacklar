namespace HackCompat\View;

use type Hacklar\DataPath;
use type Illuminate\Support\Traits\DataKeys;

/**
 * InteractsWithData over a component attribute bag's attributes. Laravel's
 * ComponentAttributeBag uses the trait directly and overrides only() and
 * except() to return bags; Hack checks that overrides keep the trait's
 * dict return type, so the bag delegates the trait's other methods to
 * this class. Values are read by exact key, as the bag's get() does.
 */
final class AttributeData implements \HackCompat\Support\InteractsWithData {
    use \Illuminate\Support\Traits\InteractsWithData;

    public function __construct(private dict<string, mixed> $attributes) {}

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
        if ($key is null) return $this->attributes;
        return
            $this->attributes[(string)$key] ?? DataPath::defaultValue($default);
    }
}
