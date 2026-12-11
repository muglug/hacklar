namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Str};
use type Illuminate\Database\Eloquent\Attributes\UseResource;
use type Illuminate\Http\Resources\Json\JsonResource;

/**
 * Laravel's TransformsToResource. toResource() takes the resource class,
 * or uses the model's UseResource attribute. Laravel then guesses
 * App\Http\Resources\XResource from the model's name; Hack cannot
 * construct a class from its name, so guessResourceName() only lists the
 * candidates and a model without the attribute must name its resource.
 */
trait TransformsToResource {
    public function toResource(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?class<JsonResource> $resourceClass = null,
    ): JsonResource {
        if ($resourceClass is null) return $this->guessResource();
        return $resourceClass::make($this);
    }

    protected function guessResource(): JsonResource {
        $resourceClass = $this->resolveResourceFromAttribute(static::class);
        if ($resourceClass is nonnull) return $resourceClass::make($this);
        throw new \LogicException(Str\format(
            'Failed to find resource class for model [%s].',
            \get_class($this),
        ));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function guessResourceName(): vec<string> {
        $modelClass = static::class;
        if (!Str\contains($modelClass, '\\Models\\')) return vec[];
        $basename = Str\split($modelClass, '\\') |> C\lastx($$);
        $relativeNamespace = Str\slice(
            $modelClass,
            (int)Str\search($modelClass, '\\Models\\') + 8,
        );
        $relativeNamespace = Str\contains($relativeNamespace, '\\')
            ? Str\strip_suffix($relativeNamespace, '\\'.$basename)
            : '';
        $potentialResource = Str\format(
            '%s\\Http\\Resources\\%s%s',
            Str\slice($modelClass, 0, (int)Str\search($modelClass, '\\Models')),
            $relativeNamespace !== '' ? $relativeNamespace.'\\' : '',
            $basename,
        );
        return vec[$potentialResource.'Resource', $potentialResource];
    }

    protected function resolveResourceFromAttribute(
        classname<mixed> $class,
    ): ?class<JsonResource> {
        return (new \ReflectionClass(\HH\classname_to_class($class)))
            ->getAttributeClass(UseResource::class)
            ?->class;
    }
}
