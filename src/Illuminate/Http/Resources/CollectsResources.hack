namespace Illuminate\Http\Resources;

use namespace HH\Lib\C;
use type Illuminate\Http\Resources\Json\{JsonResource, ResourceCollection};
use type Illuminate\Pagination\{AbstractCursorPaginator, AbstractPaginator};
use type Illuminate\Support\Collection;

/**
 * Laravel's mapping of a collection resource into its resources.
 *
 * Hack differences:
 * - The collected resource is named by a <<Collects>> attribute or the
 *   typed $collects property. Laravel's guess from the collection's class
 *   name (PostCollection collects Post or PostResource) is not ported, as
 *   Hack does not look classes up by built names, and the typed property
 *   makes Laravel's LogicException for a non-resource class unreachable.
 * - Each item becomes a resource through the collected class's make(),
 *   which checks the item against its TResource.
 * - A paginator keeps its own items, since its item type is fixed; the
 *   mapped resources are $this->collection, and the paginated response
 *   reads its links and meta from the paginator.
 * - jsonOptions() asks the first collected resource, since Hack cannot
 *   instantiate a class without its constructor; an empty collection
 *   uses no options.
 */
trait CollectsResources {
    // The cached Collects attribute values.
    protected static dict<string, ?class<JsonResource>>
        $cachedCollectsAttributes = dict[];

    // Map the given collection resource into its individual resources.
    protected function collectResource(mixed $resource): mixed {
        if ($resource is MissingValue) return $resource;
        $items = self::collectionItems($resource);
        $collects = $this->collects();
        $first = $items->first();
        $collection = $items;
        if ($collects is nonnull && !\is_a($first, $collects)) {
            $mapped = dict<arraykey, mixed>[];
            foreach ($items->all() as $key => $item) {
                $mapped[$key] = $collects::make($item);
            }
            $collection = new Collection($mapped);
        }
        ($this as ResourceCollection)->collection = $collection;
        return $resource is AbstractPaginator<_> ||
            $resource is AbstractCursorPaginator<_>
            ? $resource
            : $collection;
    }

    private static function collectionItems(
        mixed $resource,
    ): Collection<arraykey, mixed> {
        if ($resource is Collection<_, _>)
            return new Collection($resource->all());
        if ($resource is AbstractPaginator<_>)
            return new Collection($resource->items());
        if ($resource is AbstractCursorPaginator<_>)
            return new Collection($resource->items());
        invariant(
            $resource is KeyedContainer<_, _>,
            'Resource collections take arrays, collections or paginators',
        );
        $items = dict[];
        foreach ($resource as $key => $value)
            $items[$key] = $value;
        return new Collection($items);
    }

    // Get the resource that this resource collects.
    protected function collects(): ?class<JsonResource> {
        $class = static::class;
        if (!C\contains_key(static::$cachedCollectsAttributes, $class)) {
            static::$cachedCollectsAttributes[$class] = (
                new \ReflectionClass($class)
            )
                ->getAttributeClass(Attributes\Collects::class)
                ?->class;
        }
        return static::$cachedCollectsAttributes[$class] ??
            ($this as ResourceCollection)->collects;
    }

    // Get the JSON serialization options that should be applied to the
    // resource response.
    <<__Override>>
    public function jsonOptions(): int {
        if ($this->collects() is null) return 0;
        $first = ($this as ResourceCollection)->collection?->first();
        return $first is JsonResource ? $first->jsonOptions() : 0;
    }

    // Get an iterator for the resource collection.
    public function getIterator(): \HH\Iterator<mixed> {
        return (($this as ResourceCollection)->collection ?? new Collection())
            ->getIterator();
    }
}
