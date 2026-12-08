namespace Illuminate\Testing\Fluent;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Support\Arr;
use type Illuminate\Testing\Assert as PHPUnit;
use type Illuminate\Testing\AssertableJsonString;

/**
 * Laravel's fluent JSON assertions. Scopes are callbacks taking an
 * AssertableJson. Macroable is not ported (no runtime magic), and
 * Conditionable's when()/unless() take evaluated values, as elsewhere.
 * The props keep their Hack array kind, so JSON lists are vecs.
 */
<<__ConsistentConstruct>>
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class AssertableJson
    implements \Illuminate\Contracts\Support\Arrayable<arraykey, mixed> {
    use Concerns\Has;
    use Concerns\Matching;
    use Concerns\Debugging;
    use Concerns\Interaction;
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Support\Traits\Tappable;

    protected function __construct(
        protected KeyedContainer<arraykey, mixed> $props,
        protected ?string $path = null,
    ) {}

    // Compose the absolute "dot" path to the given key.
    protected function dotPath(string $key = ''): string {
        $path = $this->path;
        if ($path is null) return $key;
        return Str\trim_right($path.'.'.$key, '.');
    }

    // Retrieve a prop within the current scope using "dot" notation.
    protected function prop(?string $key = null): mixed {
        return Arr::get($this->props, $key);
    }

    // Instantiate a new "scope" at the path of the given key.
    protected function scope(
        string $key,
        (function(AssertableJson): mixed) $callback,
    ): this {
        $props = $this->prop($key);
        $path = $this->dotPath($key);
        PHPUnit::assertIsArray(
            $props,
            'Property ['.$path.'] is not scopeable.',
        );
        $scope = new static($props as KeyedContainer<_, _>, $path);
        $callback($scope);
        $scope->interacted();
        return $this;
    }

    // Instantiate a new "scope" on the first child element.
    public function first((function(AssertableJson): mixed) $callback): this {
        $props = $this->props;
        $path = $this->dotPath();
        PHPUnit::assertNotEmpty(
            $props,
            $path === ''
                ? 'Cannot scope directly onto the first element of the root level because it is empty.'
                : 'Cannot scope directly onto the first element of property ['.
                $path.
                '] because it is empty.',
        );
        $key = (string)C\first_keyx($props);
        $this->interactsWith($key);
        return $this->scope($key, $callback);
    }

    // Instantiate a new "scope" on each child element.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function each((function(AssertableJson): mixed) $callback): this {
        $props = $this->props;
        $path = $this->dotPath();
        PHPUnit::assertNotEmpty(
            $props,
            $path === ''
                ? 'Cannot scope directly onto each element of the root level because it is empty.'
                : 'Cannot scope directly onto each element of property ['.
                $path.
                '] because it is empty.',
        );
        foreach (Vec\keys($props) as $key) {
            $key = (string)$key;
            $this->interactsWith($key);
            $this->scope($key, $callback);
        }
        return $this;
    }

    // Create a new instance from an array.
    <<__NeedsConcrete>>
    public static function fromArray(
        KeyedContainer<arraykey, mixed> $data,
    ): this {
        return new static($data);
    }

    // Create a new instance from an AssertableJsonString.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    <<__NeedsConcrete>>
    public static function fromAssertableJsonString(
        AssertableJsonString $json,
    ): this {
        $data = $json->json();
        return static::fromArray($data is KeyedContainer<_, _> ? $data : vec[]);
    }

    // Get the instance as an array.
    public function toArray(): dict<arraykey, mixed> {
        return dict($this->props);
    }
}
