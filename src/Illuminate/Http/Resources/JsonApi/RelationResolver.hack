namespace Illuminate\Http\Resources\JsonApi;

use namespace HH\Lib\Vec;
use type Illuminate\Database\Eloquent\{Collection, Model};
use type Illuminate\Http\Resources\Json\{
    AnonymousResourceCollection,
    JsonResource,
};

// What reads a relationship: a resource class to show the cached relation
// with, or a callback that resolves it from the resource's model.
case type RelationResolverValue = class<JsonResource>
    | (function(mixed): mixed);

/**
 * Laravel's JSON:API relation resolver: reads one relationship of a
 * resource's model, and remembers the resource class it is shown with.
 *
 * The second argument is a resource class or a callback, as Laravel's
 * Closure|string; without a callback the relation cached on the model
 * under the name is read, as Laravel's getRelation() does.
 * A relation of many models comes back as an Eloquent Collection.
 */
final class RelationResolver {
    // The callback that reads the relation from the resource's model.
    public (function(mixed): mixed) $relationResolver;

    // The resource class the related models are shown with, if known.
    public ?class<JsonResource> $relationResourceClass = null;

    public function __construct(
        public string $relationName,
        ?RelationResolverValue $resolver = null,
    ) {
        if ($resolver is null || $resolver is string) {
            $this->relationResourceClass = $resolver;
            $this->relationResolver = (mixed $resource) ==> $resource
                is Model<_, _, _, _, _>
                ? $resource->getRelations()[$relationName] ?? null
                : null;
        } else {
            $this->relationResolver = $resolver;
        }
    }

    // Resolve the relation: an Eloquent Collection, a model or null.
    public function handle(mixed $resource): mixed {
        $resolved = ($this->relationResolver)($resource);
        if ($resolved is AnonymousResourceCollection) {
            $this->relationResourceClass ??= $resolved->collects;
            return self::models(
                Vec\map(
                    $resolved->collection?->all() ?? vec[],
                    $item ==> $item is JsonResource ? $item->resource : $item,
                ),
            );
        }
        if ($resolved is JsonApiResource) {
            // The resource's own class, as a typed class pointer: Hack has
            // no instance ::class, and collection() records static::class.
            $this->relationResourceClass ??=
                $resolved::collection(vec[])->collects;
            return $resolved->resource;
        }
        if ($resolved is vec<_>) return self::models($resolved);
        return $resolved;
    }

    // The resource class the related models are shown with, if known.
    public function resourceClass(): ?class<JsonResource> {
        return $this->relationResourceClass;
    }

    private static function models(
        Traversable<mixed> $items,
    ): Collection<\HackCompat\Database\EloquentModel> {
        $models = vec[];
        foreach ($items as $item) {
            if ($item is \HackCompat\Database\EloquentModel) $models[] = $item;
        }
        return new Collection($models);
    }
}
