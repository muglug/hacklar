namespace Illuminate\Support\Traits;

use namespace HH\Lib\{C, Str};
use type Illuminate\Database\Eloquent\Attributes\{
    UseResource,
    UseResourceCollection,
};
use type Illuminate\Http\Resources\Json\{JsonResource, ResourceCollection};

/**
 * Laravel's TransformsToResourceCollection. toResourceCollection() takes
 * the resource class as a typed class pointer, or reads the first item's
 * UseResourceCollection or UseResource attribute. Laravel then guesses
 * App\Http\Resources\XResource(Collection) from the model's name; Hack
 * cannot construct a class from its name, so without an attribute the
 * resource class must be given.
 */
trait TransformsToResourceCollection {
    abstract public function isEmpty(): bool;

    abstract public function getIterator(): \HH\Iterator<mixed>;

    // Create a new resource collection instance for the given resource.
    public function toResourceCollection(
        ?class<JsonResource> $resourceClass = null,
    ): ResourceCollection {
        if ($resourceClass is null) return $this->guessResourceCollection();
        return $resourceClass::collection($this);
    }

    // Guess the resource collection for the items.
    protected function guessResourceCollection(): ResourceCollection {
        if ($this->isEmpty()) return new ResourceCollection($this);
        $model = C\first($this->getIterator());
        if (!($model is nonnull) || !\is_object($model))
            throw new \LogicException(
                'Resource collection guesser expects the collection to contain objects.',
            );
        $className = \get_class($model);
        $collection =
            $this->resolveResourceCollectionFromAttribute(\get_class($model));
        if ($collection is nonnull) return new $collection($this);
        $resource = $this->resolveResourceFromAttribute(\get_class($model));
        if ($resource is nonnull) return $resource::collection($this);
        throw new \LogicException(Str\format(
            'Failed to find resource class for model [%s].',
            $className,
        ));
    }

    // Get the resource class from the item's class attribute. Laravel
    // takes the class name; Hack reflects on the item itself, as a class
    // name string cannot be turned into a class pointer.
    protected function resolveResourceFromAttribute(
        classname<mixed> $class,
    ): ?class<JsonResource> {
        return (new \ReflectionClass(\HH\classname_to_class($class)))
            ->getAttributeClass(UseResource::class)
            ?->class;
    }

    // Get the resource collection class from the item's class attribute.
    protected function resolveResourceCollectionFromAttribute(
        classname<mixed> $class,
    ): ?class<ResourceCollection> {
        return (new \ReflectionClass(\HH\classname_to_class($class)))
            ->getAttributeClass(UseResourceCollection::class)
            ?->class;
    }
}
