namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Vec};
use type HackCompat\Database\EloquentModel;

/**
 * Laravel's Eloquent Collection over the ported Support\Collection.
 *
 * Differences forced by the typed port:
 * - Query builders return vec<TModel>; wrap results with the model's
 *   newCollection(), or new Collection($models).
 * - find() takes one key or model; findMany-style lookups use only().
 * - load() and loadMissing() take the models' relation labels, through
 *   a where constraint binding TModel to HasRelations of its relations
 *   enum, and load them in one batch for the whole collection; nested and
 *   constrained loads go through loadEager() and loadMissingEager(), as on
 *   Model. loadMorph() and loadMorphCount() take the morph-to label, a
 *   target that picks one morph type's models and that type's relation
 *   labels, one call per type, where Laravel maps each morph class to its
 *   relations.
 * - The aggregate loaders (loadCount, loadSum and so on) take the models'
 *   relation labels and are available when TModel is a Model;
 *   loadAggregate() takes the typed projections a resolved relation
 *   builds, as Builder::withAggregate() does.
 * - fresh() reloads each model by its key on its own connection.
 * - toQuery() is available when TModel is a Model, through a where
 *   constraint, since Hack cannot bound TModel by Model<_, _, _, _, _>.
 * - Relationship autoloading takes the relation's name: the typed
 *   relations load by name through loadMissingRelationPaths().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Models name their own collection subclasses with CollectedBy. */
class Collection<TModel as EloquentModel>
    extends \Illuminate\Support\Collection<int, TModel>
    implements \Illuminate\Contracts\Queue\QueueableCollection {
    public function __construct(Traversable<TModel> $items = vec[]) {
        parent::__construct(vec($items));
    }

    private function newEloquent(
        Traversable<TModel> $items,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        return new \Illuminate\Database\Eloquent\Collection($items);
    }

    // The model with the key, or the model itself when it is in the
    // collection; the default otherwise.
    public function find(mixed $key, ?TModel $default = null): ?TModel {
        if ($key is EloquentModel) $key = $key->getKey();
        foreach ($this->items as $model) {
            if (self::sameKey($model->getKey(), $key)) return $model;
        }
        return $default;
    }

    public function findOrFail(mixed $key): TModel {
        $model = $this->find($key);
        if ($model is nonnull) return $model;
        $exception = new ModelNotFoundException();
        $first = C\first($this->items);
        if ($first is nonnull) {
            $exception->setModel(\get_class($first), vec[self::keyOf($key)]);
        }
        throw $exception;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function load<TRelations>(
        \HH\EnumClass\Label<TRelations, \Hacklar\EagerLoad<TModel>>
            ...$relations
    ): Awaitable<this>
    where
        TModel as \HackCompat\Database\HasRelations<TRelations> {
        await $this->loadRelations($this->resolveLoads($relations), false);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function loadMissing<TRelations>(
        \HH\EnumClass\Label<TRelations, \Hacklar\EagerLoad<TModel>>
            ...$relations
    ): Awaitable<this>
    where
        TModel as \HackCompat\Database\HasRelations<TRelations> {
        await $this->loadRelations($this->resolveLoads($relations), true);
        return $this;
    }

    /**
     * load() and loadMissing() for composed eager loads that no label
     * names: nested (Laravel's 'posts.comments') and constrained (Laravel's
     * ['posts' => fn($query) => ...]), built from the resolved relation, as
     * in Posts::relation(#comments)->with(...); see Model::loadEager().
     */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function loadEager(
        \Hacklar\EagerLoad<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations(vec($relations), false);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function loadMissingEager(
        \Hacklar\EagerLoad<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations(vec($relations), true);
        return $this;
    }

    // The relations the labels name, resolved on the collection's model.
    private function resolveLoads<TRelations>(
        vec<\HH\EnumClass\Label<TRelations, \Hacklar\EagerLoad<TModel>>>
            $relations,
    ): vec<\Hacklar\EagerLoad<TModel>>
    where
        TModel as \HackCompat\Database\HasRelations<TRelations> {
        $first = C\first($this->items);
        if ($first is null) return vec[];
        return Vec\map(
            $relations,
            $relation ==> \HackCompat\Database\relation_of($first, $relation),
        );
    }

    private async function loadRelations(
        vec<\Hacklar\EagerLoad<TModel>> $relations,
        bool $missing,
    ): Awaitable<void> {
        $first = C\first($this->items);
        if ($first is null) return;
        $state = new \Hacklar\EagerLoadState($missing);
        await $state->loadSelections(
            $first->getConnection(),
            vec($this->items),
            $relations,
        );
    }

    // Laravel's loadMorph: loads relations on the related models of one
    // morph type, loading the morph-to relation first where it is missing.
    // Laravel maps each morph class to its relations in one call; here the
    // target picks one type's models, as morphWith() does, and each type
    // is its own call.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function loadMorph<
        TRelations,
        TValue,
        TRelated as \HackCompat\Database\HasRelations<TRelatedRelations>,
        TRelatedRelations,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<TRelatedRelations, \Hacklar\EagerLoad<TRelated>>
            ...$relations
    ): Awaitable<this>
    where
        TModel as \HackCompat\Database\HasRelations<TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        $db = $first->getConnection();
        $related = await \HackCompat\Database\relation_of($first, $relation)
            ->morphTargets($db, vec($this->items), $target);
        $model = C\first($related);
        if ($model is nonnull)
            await (new \Hacklar\EagerLoadState())->loadSelections(
                $db,
                $related,
                Vec\map(
                    $relations,
                    $label ==> \HackCompat\Database\relation_of($model, $label),
                ),
            );
        return $this;
    }

    // Laravel's loadMorphCount: relation counts on the related models of
    // one morph type, picked by the target as in loadMorph().
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphCount<
        TRelations,
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<
            TRelatedRelations,
            \Hacklar\AggregateRelation<TRelated>,
        > ...$relations
    ): Awaitable<this>
    where
        TModel as \HackCompat\Database\HasRelations<TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        foreach (
            await \HackCompat\Database\relation_of($first, $relation)
                ->morphTargets(
                    $first->getConnection(),
                    vec($this->items),
                    $target,
                ) as $model
        )
            await $model->loadAggregate(
                ...Vec\map(
                    $relations,
                    $label ==> \HackCompat\Database\relation_of($model, $label)
                        ->count(),
                )
            );
        return $this;
    }

    // Laravel's loadAggregate: the models' relation aggregates, loaded in
    // one query on their keys.
    public async function loadAggregate<
        TFields,
        TInsert,
        TUpdate,
        TSelf,
        TRelations,
    >(\Hacklar\RelationAggregate<TSelf, mixed> ...$relations): Awaitable<this>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        await $first->loadAggregateForModels(vec($this->items), ...$relations);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function loadCount<
        TFields,
        TInsert,
        TUpdate,
        TSelf,
        TRelations,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelation<TSelf>>
            ...$relations
    ): Awaitable<this>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        return await $this->loadAggregate<
            TFields,
            TInsert,
            TUpdate,
            TSelf,
            TRelations,
        >(...Vec\map(
            $relations,
            $label ==>
                \HackCompat\Database\relation_of($first, $label)->count(),
        ));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function loadExists<
        TFields,
        TInsert,
        TUpdate,
        TSelf,
        TRelations,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelation<TSelf>>
            ...$relations
    ): Awaitable<this>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        return await $this->loadAggregate<
            TFields,
            TInsert,
            TUpdate,
            TSelf,
            TRelations,
        >(
            ...Vec\map(
                $relations,
                $label ==>
                    \HackCompat\Database\relation_of($first, $label)->exists(),
            )
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadSum<
        TFields,
        TInsert,
        TUpdate,
        TSelf,
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as ?num,
        TRelations,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TSelf,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        return await $this->loadAggregate<
            TFields,
            TInsert,
            TUpdate,
            TSelf,
            TRelations,
        >(\HackCompat\Database\relation_of($first, $relations)->sum($column));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadAvg<
        TFields,
        TInsert,
        TUpdate,
        TSelf,
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as ?num,
        TRelations,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TSelf,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        return await $this->loadAggregate<
            TFields,
            TInsert,
            TUpdate,
            TSelf,
            TRelations,
        >(\HackCompat\Database\relation_of($first, $relations)->avg($column));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMin<
        TFields,
        TInsert,
        TUpdate,
        TSelf,
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
        TRelations,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TSelf,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        return await $this->loadAggregate<
            TFields,
            TInsert,
            TUpdate,
            TSelf,
            TRelations,
        >(\HackCompat\Database\relation_of($first, $relations)->min($column));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMax<
        TFields,
        TInsert,
        TUpdate,
        TSelf,
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
        TRelations,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TSelf,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null) return $this;
        return await $this->loadAggregate<
            TFields,
            TInsert,
            TUpdate,
            TSelf,
            TRelations,
        >(\HackCompat\Database\relation_of($first, $relations)->max($column));
    }

    // Laravel's toQuery: a query for the collection's models by key.
    public function toQuery<TFields, TInsert, TUpdate, TSelf, TRelations>(
    ): Builder<TFields, TSelf, TRelations>
    where
        TModel as Model<TFields, TInsert, TUpdate, TSelf, TRelations> {
        $first = C\first($this->items);
        if ($first is null)
            throw new \LogicException(
                'Unable to create query for empty collection.',
            );
        $class = \get_class($first);
        if (C\any($this->items, $model ==> \get_class($model) !== $class))
            throw new \LogicException(
                'Unable to create query for collection with mixed types.',
            );
        return $first->newModelQuery()->whereRaw(\Hacklar\Sql::inList(
            $first->getKeyName(),
            Vec\map($this->modelKeys(), $key ==> \Hacklar\Value::scalar($key)),
        ));
    }

    // Laravel's withRelationshipAutoloading: a lazy relation read on any of
    // the models loads that relation for all of them.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withRelationshipAutoloading(): this {
        $context = \spl_object_hash($this) as string;
        $callback = (string $relation) ==>
            $this->loadMissingRelationshipChain(vec[$relation]);
        foreach ($this->items as $model) {
            if (!$model->hasRelationAutoloadCallback())
                $model->autoloadRelationsUsing($callback, $context);
        }
        return $this;
    }

    // Loads the dotted relation paths on the models that do not have them.
    public async function loadMissingRelationshipChain(
        vec<string> $paths,
    ): Awaitable<void> {
        $first = C\first($this->items);
        if ($first is null) return;
        await $first->loadMissingRelationPaths(vec($this->items), $paths);
    }

    // Laravel's loadMissingRelation: one dotted relation path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function loadMissingRelation(string $path): Awaitable<void> {
        return $this->loadMissingRelationshipChain(vec[$path]);
    }

    <<__Override>>
    public function contains(mixed $key): bool {
        if ($key is EloquentModel)
            return C\any($this->items, $model ==> $model->is($key));
        if ($key is arraykey)
            return C\any(
                $this->items,
                $model ==> self::sameKey($model->getKey(), $key),
            );
        return parent::contains($key);
    }

    <<__Override>>
    public function doesntContain(mixed $key): bool {
        return !$this->contains($key);
    }

    public function modelKeys(): vec<mixed> {
        return Vec\map($this->items, $model ==> $model->getKey());
    }

    // Each model reloaded from the database; missing models are dropped.
    public async function fresh(
    ): Awaitable<\Illuminate\Database\Eloquent\Collection<TModel>> {
        $fresh = vec[];
        foreach ($this->items as $model) {
            $reloaded = await $model->fresh();
            if ($reloaded is nonnull) $fresh[] = $reloaded;
        }
        return $this->newEloquent($fresh);
    }

    <<__Override>>
    public function diff(
        Traversable<TModel> $items,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $dictionary = $this->getDictionary($items);
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> !C\contains_key($dictionary, self::key($model)),
        ));
    }

    <<__Override>>
    public function intersect(
        Traversable<TModel> $items,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $dictionary = $this->getDictionary($items);
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> C\contains_key($dictionary, self::key($model)),
        ));
    }

    <<__Override>>
    public function unique(
        ?(function(TModel, int): mixed) $key = null,
        bool $strict = false,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        if ($key is nonnull)
            return $this->newEloquent(parent::unique($key, $strict));
        return $this->newEloquent(vec($this->getDictionary()));
    }

    // The models with the given keys, as Laravel's only($keys).
    <<__Override>>
    public function only(
        Traversable<mixed> $keys,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $wanted = keyset(Vec\map($keys, $key ==> self::keyOf($key)));
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> C\contains_key($wanted, self::key($model)),
        ));
    }

    <<__Override>>
    public function except(
        Traversable<mixed> $keys,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $skip = keyset(Vec\map($keys, $key ==> self::keyOf($key)));
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> !C\contains_key($skip, self::key($model)),
        ));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function makeHidden(
        Concerns\VisibilityAttributes $attributes,
    ): this {
        foreach ($this->items as $model)
            $model->makeHidden($attributes);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function mergeHidden(vec<string> $attributes): this {
        foreach ($this->items as $model)
            $model->mergeHidden($attributes);
        return $this;
    }

    public function setHidden(vec<string> $hidden): this {
        foreach ($this->items as $model)
            $model->setHidden($hidden);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function makeVisible(
        Concerns\VisibilityAttributes $attributes,
    ): this {
        foreach ($this->items as $model)
            $model->makeVisible($attributes);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function mergeVisible(vec<string> $attributes): this {
        foreach ($this->items as $model)
            $model->mergeVisible($attributes);
        return $this;
    }

    public function setVisible(vec<string> $visible): this {
        foreach ($this->items as $model)
            $model->setVisible($visible);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function append(Attributes\AppendSelection $attributes): this {
        $names = $attributes is string ? vec[$attributes] : $attributes;
        foreach ($this->items as $model)
            $model->mergeAppends($names);
        return $this;
    }

    public function setAppends(vec<string> $appends): this {
        foreach ($this->items as $model)
            $model->setAppends($appends);
        return $this;
    }

    public function withoutAppends(): this {
        return $this->setAppends(vec[]);
    }

    // The models keyed by their primary keys.
    public function getDictionary(
        ?Traversable<TModel> $items = null,
    ): dict<arraykey, TModel> {
        $dictionary = dict[];
        foreach ($items ?? $this->items as $model)
            $dictionary[self::key($model)] = $model;
        return $dictionary;
    }

    public function getQueueableClass(): ?string {
        $classes = keyset[];
        foreach ($this->items as $model)
            $classes[] = \get_class($model);
        if (C\count($classes) > 1)
            throw new \LogicException(
                'Queueing collections with multiple model types is not supported.',
            );
        return C\first($classes);
    }

    // Each model's queueable id, which a model with a binary key (or a
    // pivot) gives in a JSON-safe form.
    public function getQueueableIds(): vec<mixed> {
        return Vec\map(
            $this->items,
            $model ==> $model is Model<_, _, _, _, _>
                ? $model->getQueueableId()
                : $model->getKey(),
        );
    }

    // The relations loaded on every model of the collection.
    public function getQueueableRelations(): vec<string> {
        $relations = null;
        foreach ($this->items as $model) {
            $loaded = $model->getQueueableRelations();
            $relations = $relations is null
                ? $loaded
                : Vec\filter($relations, $name ==> C\contains($loaded, $name));
        }
        return $relations ?? vec[];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getQueueableConnection(): ?string {
        $connections = keyset[];
        foreach ($this->items as $model)
            $connections[] = $model->getConnectionName() ?? '';
        if (C\count($connections) > 1)
            throw new \LogicException(
                'Queueing collections with multiple model connections is not supported.',
            );
        $connection = C\first($connections);
        return $connection === '' ? null : $connection;
    }

    // Laravel's getQueueableModelClass: the class a queued model is
    // restored as.
    protected function getQueueableModelClass(EloquentModel $model): string {
        return \get_class($model);
    }

    // Laravel's getDictionaryKey: the dictionary key for a model key.
    protected function getDictionaryKey(mixed $attribute): arraykey {
        return self::keyOf($attribute);
    }

    private static function key(EloquentModel $model): arraykey {
        return self::keyOf($model->getKey());
    }

    private static function keyOf(mixed $key): arraykey {
        if ($key is EloquentModel) $key = $key->getKey();
        if ($key is arraykey) return $key;
        return $key is float ? (string)$key : '';
    }

    private static function sameKey(mixed $left, mixed $right): bool {
        if ($left is null || $right is null) return false;
        return (string)self::keyOf($left) === (string)self::keyOf($right);
    }
}
