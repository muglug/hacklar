namespace Illuminate\Http\Resources\JsonApi\Concerns;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HackCompat\Http\Resources\JsonApi\GenericJsonApiResource;
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Database\Eloquent\Relations\Relation;
use type Illuminate\Http\Resources\Json\JsonResource;
use type Illuminate\Http\Resources\JsonApi\{
    JsonApiRequest,
    JsonApiResource,
    RelationResolver,
};
use type Illuminate\Http\Resources\JsonApi\Exceptions\ResourceIdentificationException
;
use type Illuminate\Support\Collection;

// A related resource with the type and id it was identified by, and
// whether the type and id alone tell its included object apart.
type JsonApiLoadedRelationship = (JsonApiResource, string, string, bool);

/**
 * Laravel's resolution of a JSON:API resource object: its identifier,
 * attributes, relationships, links, meta and included resources.
 *
 * Hack differences:
 * - Attributes given by name (an integer key) are read from the model's
 *   array form, or the keyed resource, where Laravel reads the property;
 *   values are not passed through value(), as in
 *   ConditionallyLoadsAttributes.
 * - toRelationships() keys every relationship by name, to null, a
 *   resource class or a callback; Laravel also takes a list of names.
 * - Relations are loaded by name with the model's
 *   loadMissingRelationPaths(), which loads the requested dotted paths
 *   that name relations of each model; Laravel loads only the ones each
 *   resource lists. Loading is asynchronous and resolve() is not, so it
 *   is joined there.
 * - Related models are not hydrated with their pivot, so an included
 *   object is told apart by its type and id alone, and a single related
 *   pivot model is not singled out; includedResourceHash() is not ported.
 * - Visited models are tracked by object hash, where Laravel uses a
 *   WeakMap.
 */
trait ResolvesJsonApiElements {
    require class JsonApiResource;

    // Whether the request's fields and include query parameters are used.
    protected bool $usesRequestQueryString = true;

    // Whether relationships loaded on the model are shown when the request
    // names none.
    protected bool $includesPreviouslyLoadedRelationships = false;

    // The relationships requested by the parent resource, if any.
    public ?vec<string> $requestedRelationships = null;

    // The related resources found while compiling the relationships.
    public ?vec<JsonApiLoadedRelationship> $loadedRelationshipsMap = null;

    // The relationship identifiers by relationship name.
    protected dict<string, mixed> $loadedRelationshipIdentifiers = dict[];

    // The maximum depth of nested included relationships.
    public static int $maxRelationshipDepth = 5;

    // Set the maximum depth of nested included relationships.
    public static function maxRelationshipDepth(int $depth): void {
        static::$maxRelationshipDepth = $depth < 0 ? 0 : $depth;
    }

    // Resolve the resource object.
    protected function resolveResourceObject(
        JsonApiRequest $request,
    ): dict<string, mixed> {
        $resourceType = $this->resolveResourceType($request);
        $object = dict[
            'id' => $this->resolveResourceIdentifier($request),
            'type' => $resourceType,
        ];
        $members = dict[
            'attributes' =>
                $this->resolveResourceAttributes($request, $resourceType),
            'relationships' =>
                $this->resolveResourceRelationshipIdentifiers($request),
            'links' => $this->resolveResourceLinks($request),
            'meta' => $this->resolveResourceMetaInformation($request),
        ];
        foreach ($members as $key => $value) {
            if (!C\is_empty($value)) $object[$key] = $value;
        }
        return $object;
    }

    // Resolve the resource object's id.
    public function resolveResourceIdentifier(JsonApiRequest $request): string {
        $resourceId = $this->toId($request->request());
        if ($resourceId is nonnull) return (string)$resourceId;
        $resource = $this->resource;
        if (!($resource is Model<_, _, _, _, _>))
            throw ResourceIdentificationException::attemptingToDetermineIdFor(
                $this,
            );
        return (string)$resource->getKey();
    }

    // Resolve the resource object's type.
    public function resolveResourceType(JsonApiRequest $request): string {
        $resourceType = $this->toType($request->request());
        if ($resourceType is nonnull) return $resourceType;
        if (static::class !== GenericJsonApiResource::class) {
            $name = \class_basename(static::class);
            if (Str\ends_with($name, 'Resource') && $name !== 'Resource')
                $name = Str\strip_suffix($name, 'Resource');
            return \Illuminate\Support\Str::pluralStudly(
                \Illuminate\Support\Str::snake($name),
            );
        }
        $resource = $this->resource;
        if (!($resource is Model<_, _, _, _, _>))
            throw ResourceIdentificationException::attemptingToDetermineTypeFor(
                $this,
            );
        $modelClassName = \get_class($resource);
        $morphAlias = Relation::getMorphAlias($modelClassName);
        return \Illuminate\Support\Str::pluralStudly(
            \Illuminate\Support\Str::snake(
                $morphAlias !== $modelClassName
                    ? $morphAlias
                    : \class_basename($modelClassName),
            ),
        );
    }

    // Resolve the resource's attributes, limited to the requested sparse
    // fieldset.
    protected function resolveResourceAttributes(
        JsonApiRequest $request,
        string $resourceType,
    ): KeyedContainer<arraykey, mixed> {
        $data = $this->toAttributes($request->request());
        if ($data is Arrayable<_, _>) {
            $data = $data->toArray();
        } else if ($data is \JsonSerializable) {
            $data = $data->jsonSerialize();
        }
        if ($data is null) {
            $data = dict[];
        } else if (!($data is KeyedContainer<_, _>)) {
            $data = vec[$data];
        }
        $usesSparseFieldset = $this->usesRequestQueryString &&
            $request->hasSparseFieldset($resourceType);
        $sparseFieldset =
            $usesSparseFieldset ? $request->sparseFields($resourceType) : vec[];
        $attributes = dict[];
        foreach ($this->filter($data) as $key => $value) {
            if ($key is int) {
                $name = (string)$value;
                $attributes[$name] = $this->attributeNamed($name);
            } else {
                $attributes[$key] = $value;
            }
        }
        if ($usesSparseFieldset)
            $attributes = Dict\filter_keys(
                $attributes,
                $key ==> C\contains($sparseFieldset, $key),
            );
        return $this->filter($attributes);
    }

    // The attribute of the model's array form, or the keyed resource.
    private function attributeNamed(string $name): mixed {
        $resource = $this->resource;
        if ($resource is Model<_, _, _, _, _>)
            return $resource->attributesToArray()[$name] ?? null;
        if ($resource is KeyedContainer<_, _>) return $resource[$name] ?? null;
        return null;
    }

    // Resolve the resource's relationship identifiers.
    protected function resolveResourceRelationshipIdentifiers(
        JsonApiRequest $request,
    ): KeyedContainer<arraykey, mixed> {
        if (!($this->resource is Model<_, _, _, _, _>)) return dict[];
        $this->compileResourceRelationships($request);
        return Dict\map(
            $this->filter($this->loadedRelationshipIdentifiers),
            $relation ==> $relation ?? dict['data' => null],
        );
    }

    // Compile the requested relationships of the resource's model.
    protected function compileResourceRelationships(
        JsonApiRequest $request,
    ): void {
        if ($this->loadedRelationshipsMap is nonnull) return;
        $model = $this->resource;
        invariant($model is Model<_, _, _, _, _>, 'The resource is a model');
        $sparseIncluded = $this->requestedResourceRelationships($request);
        $resolvers = dict[];
        foreach (
            $this->toRelationships($request->request()) as $key => $value
        ) {
            $resolver = new RelationResolver($key, $value);
            $resolvers[$resolver->relationName] = $resolver;
        }
        $resolvers = Dict\filter_keys(
            $resolvers,
            $name ==> C\contains($sparseIncluded, $name),
        );
        self::loadMissing(vec[$model], Vec\keys($resolvers));
        $this->loadedRelationshipsMap = vec[];
        $identifiers = dict[];
        foreach ($resolvers as $relationName => $relationResolver) {
            $identifiers[$relationName] =
                $this->compileResourceRelationshipUsingResolver(
                    $request,
                    $relationResolver,
                    $relationResolver->handle($model),
                );
        }
        $this->loadedRelationshipIdentifiers = $identifiers;
    }

    // Compile one relationship's identifiers, recording the related
    // resources.
    protected function compileResourceRelationshipUsingResolver(
        JsonApiRequest $request,
        RelationResolver $relationResolver,
        mixed $relatedModels,
    ): mixed {
        $relationName = $relationResolver->relationName;
        $resourceClass = $relationResolver->resourceClass();
        $requestedRelationships =
            $this->requestedResourceRelationships($request, $relationName);

        if ($relatedModels is \Illuminate\Support\Collection<_, _>) {
            $models = vec($relatedModels->all());
            if (C\is_empty($models)) return dict['data' => vec[]];
            if (!C\is_empty($requestedRelationships))
                $this->loadMissingRequestedRelationships(
                    $models,
                    $requestedRelationships,
                );
            return dict[
                'data' => Vec\map(
                    $models,
                    $model ==> $this->identifyRelated(
                        $request,
                        $model,
                        $resourceClass,
                        $requestedRelationships,
                    ),
                ),
            ];
        }
        if ($relatedModels is null) return null;
        return dict[
            'data' => $this->identifyRelated(
                $request,
                $relatedModels,
                $resourceClass,
                $requestedRelationships,
            ),
        ];
    }

    // The identifier of a related model, recording its resource.
    private function identifyRelated(
        JsonApiRequest $request,
        mixed $relatedModel,
        ?class<JsonResource> $resourceClass,
        vec<string> $requestedRelationships,
    ): dict<string, string> {
        $relatedResource = self::relatedResource($relatedModel, $resourceClass);
        $relatedResource->requestedRelationships = $requestedRelationships;
        if (!C\is_empty($requestedRelationships))
            $relatedResource->includePreviouslyLoadedRelationships()
                ->compileResourceRelationships($request);
        $type = $relatedResource->resolveResourceType($request);
        $id = $relatedResource->resolveResourceIdentifier($request);
        $map = $this->loadedRelationshipsMap ?? vec[];
        $map[] = tuple($relatedResource, $type, $id, true);
        $this->loadedRelationshipsMap = $map;
        return dict['id' => $id, 'type' => $type];
    }

    // The related model's resource: the named class, the model's own
    // resource, or a plain JsonApiResource when it has none.
    private static function relatedResource(
        mixed $model,
        ?class<JsonResource> $resourceClass,
    ): JsonApiResource {
        try {
            $resource = $resourceClass is nonnull
                ? $resourceClass::make($model)
                : (
                    $model is Model<_, _, _, _, _> ? $model->toResource() : null
                );
        } catch (\Throwable $_) {
            $resource = null;
        }
        if ($resource is JsonApiResource) return $resource;
        return new GenericJsonApiResource(
            $resource is JsonResource ? $resource->resource : $model,
        );
    }

    // Load the requested relationships, and the ones nested under them,
    // that the models do not have loaded yet.
    public function loadMissingRequestedRelationshipsOn(
        JsonApiRequest $request,
        Collection<arraykey, mixed> $models,
    ): void {
        $requestedRelationships = vec[];
        foreach ($this->requestedResourceRelationships($request) as $name) {
            $requestedRelationships[] = $name;
            foreach (
                $this->requestedResourceRelationships($request, $name) as
                    $nested
            )
                $requestedRelationships[] = $name.'.'.$nested;
        }
        if (!C\is_empty($requestedRelationships))
            $this->loadMissingRequestedRelationships(
                vec($models->all()),
                $requestedRelationships,
            );
    }

    // Load the requested relationship paths on the related models.
    protected function loadMissingRequestedRelationships(
        vec<mixed> $relatedModels,
        vec<string> $requestedRelationships,
    ): void {
        self::loadMissing($relatedModels, $requestedRelationships);
    }

    // Load the relation paths the models do not have loaded, grouped by
    // model class. resolve() is synchronous, as in Laravel, so the loading
    // is joined.
    private static function loadMissing(
        vec<mixed> $models,
        vec<string> $paths,
    ): void {
        if (C\is_empty($paths)) return;
        $groups = dict[];
        foreach ($models as $model) {
            if ($model is Model<_, _, _, _, _>) {
                $class = \get_class($model);
                $groups[$class] ??= vec[];
                $groups[$class][] = $model;
            }
        }
        foreach ($groups as $group) {
            \HH\Asio\join(
                C\firstx($group)->loadMissingRelationPaths($group, $paths),
            );
        }
    }

    // The relationships requested of this resource, or the paths requested
    // under one of them.
    protected function requestedResourceRelationships(
        JsonApiRequest $request,
        ?string $relationName = null,
    ): vec<string> {
        $requested = $this->requestedRelationships;
        if ($requested is null) {
            if ($this->includesPreviouslyLoadedRelationships)
                return $relationName is null
                    ? $this->loadedRelationNames()
                    : vec[];
            return $request->sparseIncluded($relationName) ?? vec[];
        }
        if ($relationName is null) {
            $names = Vec\map(
                $requested,
                $relationship ==> Str\split($relationship, '.', 2)[0],
            );
            if ($this->includesPreviouslyLoadedRelationships)
                $names = Vec\concat($names, $this->loadedRelationNames());
            return Vec\unique($names);
        }
        $prefix = $relationName.'.';
        return Vec\filter($requested, $r ==> Str\starts_with($r, $prefix))
            |> Vec\map($$, $r ==> Str\strip_prefix($r, $prefix));
    }

    private function loadedRelationNames(): vec<string> {
        $resource = $this->resource;
        return $resource is Model<_, _, _, _, _>
            ? Vec\keys($resource->getRelations())
            : vec[];
    }

    // Resolve the included resource objects of the requested
    // relationships, following each included resource's own.
    public function resolveIncludedResourceObjects(
        JsonApiRequest $request,
    ): Collection<int, dict<string, mixed>> {
        $resource = $this->resource;
        if (!($resource is Model<_, _, _, _, _>)) return new Collection();
        $this->compileResourceRelationships($request);
        $relations = vec[];
        $index = 0;
        // Visited models by object and type, so circular relations (as
        // chaperone() makes) end, while the same model may still be
        // included under another resource type.
        $visitedObjects = dict[
            (string)\spl_object_hash($resource) =>
                keyset[$this->resolveResourceType($request)],
        ];
        while ($index < C\count($this->loadedRelationshipsMap ?? vec[])) {
            list($resourceInstance, $type, $id, $_) = (
                $this->loadedRelationshipsMap ?? vec[]
            )[$index];
            $index++;
            $underlyingResource = $resourceInstance->resource;
            if (\is_object($underlyingResource)) {
                $hash = (string)\spl_object_hash($underlyingResource);
                if (C\contains($visitedObjects[$hash] ?? keyset[], $type))
                    continue;
                $visitedObjects[$hash] ??= keyset[];
                $visitedObjects[$hash][] = $type;
            }
            $relationsData = $resourceInstance
                ->includePreviouslyLoadedRelationships()
                ->resolve($request->request());
            $this->loadedRelationshipsMap = Vec\concat(
                $this->loadedRelationshipsMap ?? vec[],
                $resourceInstance->loadedRelationshipsMap ?? vec[],
            );
            $data = $relationsData['data'] ?? null;
            $included = dict['id' => $id, 'type' => $type];
            foreach (
                vec['attributes', 'relationships', 'links', 'meta'] as $key
            ) {
                $value =
                    $data is KeyedContainer<_, _> ? $data[$key] ?? null : null;
                if ($value is nonnull) $included[$key] = $value;
            }
            $included['_uniqueKey'] = $id.':'.$type;
            $relations[] = $included;
        }
        return new Collection($relations);
    }

    // Resolve the resource's links.
    protected function resolveResourceLinks(
        JsonApiRequest $request,
    ): dict<string, mixed> {
        return $this->toLinks($request->request());
    }

    // Resolve the resource's meta information.
    protected function resolveResourceMetaInformation(
        JsonApiRequest $request,
    ): dict<string, mixed> {
        return $this->toMeta($request->request());
    }

    // Use (or ignore) the request's fields and include query parameters.
    public function respectFieldsAndIncludesInQueryString(
        bool $value = true,
    ): this {
        $this->usesRequestQueryString = $value;
        return $this;
    }

    // Ignore the request's fields and include query parameters.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ignoreFieldsAndIncludesInQueryString(): this {
        return $this->respectFieldsAndIncludesInQueryString(false);
    }

    // Show the relationships loaded on the model when none are requested.
    public function includePreviouslyLoadedRelationships(): this {
        $this->includesPreviouslyLoadedRelationships = true;
        return $this;
    }
}
