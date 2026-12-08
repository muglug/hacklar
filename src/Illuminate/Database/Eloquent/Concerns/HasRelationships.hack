namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Dict, Keyset, Str, Vec};
use namespace Hacklar;
use type Illuminate\Database\Eloquent\{Builder, Model};
use namespace Illuminate\Database\Eloquent\Relations;

trait HasRelationships<TModel> {
    private dict<string, shape(
        'relation' => Hacklar\NamedRelation<TModel>,
        'value' => mixed,
    )> $relations = dict[];

    abstract protected function modelForRelations(): TModel;
    abstract public function getConnection(): Hacklar\Executor;
    abstract public function getAttributes(
    )[]: dict<string, \HackCompat\Scalar>;
    abstract public function getKeyName(): string;

    /**
     * Relation builders. Laravel takes the related class name and guesses
     * missing keys from naming conventions. Here the caller passes the
     * related model's query, since a class name cannot construct a typed
     * query without reflection, and the related key as its typed column;
     * generated relation methods supply every argument from the schema.
     */
    protected function hasOneThrough<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as arraykey,
    >(
        TRelatedQuery $query,
        string $through,
        string $firstKey,
        Hacklar\Column<TKey> $secondKey,
        ?string $localKey = null,
        string $secondLocalKey = 'id',
    ): Relations\HasOneThrough<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        TKey,
    > {
        $localKey ??= $this->getKeyName();
        return new Relations\HasOneThrough<
            TRelatedFields,
            TRelated,
            TModel,
            TRelatedQuery,
            TKey,
        >(
            $query,
            $this->modelForRelations(),
            $through,
            $firstKey,
            $secondKey,
            $localKey,
            $secondLocalKey,
            () ==> $this->relationKey($localKey),
        );
    }

    protected function hasManyThrough<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as arraykey,
    >(
        TRelatedQuery $query,
        string $through,
        string $firstKey,
        Hacklar\Column<TKey> $secondKey,
        ?string $localKey = null,
        string $secondLocalKey = 'id',
    ): Relations\HasManyThrough<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        TKey,
    > {
        $localKey ??= $this->getKeyName();
        return new Relations\HasManyThrough<
            TRelatedFields,
            TRelated,
            TModel,
            TRelatedQuery,
            TKey,
        >(
            $query,
            $this->modelForRelations(),
            $through,
            $firstKey,
            $secondKey,
            $localKey,
            $secondLocalKey,
            () ==> $this->relationKey($localKey),
        );
    }

    // $pivot builds the pivot table's model from raw pivot attributes.
    protected function belongsToMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        T as arraykey,
        TPivot,
    >(
        TRelatedQuery $query,
        string $table,
        string $foreignPivotKey,
        string $relatedPivotKey,
        string $parentKey,
        Hacklar\Column<T> $relatedKey,
        (function(\HackCompat\RawRow, bool): TPivot) $pivot,
        ?string $relation = null,
    ): Relations\BelongsToMany<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        T,
        TPivot,
    > {
        return new Relations\BelongsToMany<
            TRelatedFields,
            TRelated,
            TModel,
            TRelatedQuery,
            T,
            TPivot,
        >(
            $query,
            $this->modelForRelations(),
            $table,
            $foreignPivotKey,
            $relatedPivotKey,
            $parentKey,
            $relatedKey,
            () ==> $this->relationKey($parentKey),
            $pivot,
            $relation,
        );
    }

    /**
     * The morph type column is "{$name}_type", as in Laravel. The morph
     * class defaults to the morph map alias of this model, or of the related
     * model when $inverse is true.
     */
    protected function morphToMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        T as arraykey,
        TPivot,
    >(
        TRelatedQuery $query,
        string $name,
        string $table,
        string $foreignPivotKey,
        string $relatedPivotKey,
        string $parentKey,
        Hacklar\Column<T> $relatedKey,
        (function(\HackCompat\RawRow, bool): TPivot) $pivot,
        ?string $relation = null,
        bool $inverse = false,
        ?string $morphClass = null,
    ): Relations\MorphToMany<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        T,
        TPivot,
    > {
        if ($morphClass is null) {
            $morphed =
                $inverse ? $query->getModel() : $this->modelForRelations();
            invariant(
                $morphed is Model<_, _, _, _>,
                'Expected an Eloquent model',
            );
            $morphClass =
                Relations\Relation::getMorphAlias(\get_class($morphed));
        }
        return new Relations\MorphToMany<
            TRelatedFields,
            TRelated,
            TModel,
            TRelatedQuery,
            T,
            TPivot,
        >(
            $query,
            $this->modelForRelations(),
            $name.'_type',
            $morphClass,
            $table,
            $foreignPivotKey,
            $relatedPivotKey,
            $parentKey,
            $relatedKey,
            () ==> $this->relationKey($parentKey),
            $pivot,
            $relation,
            $inverse,
        );
    }

    protected function morphedByMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        T as arraykey,
        TPivot,
    >(
        TRelatedQuery $query,
        string $name,
        string $table,
        string $foreignPivotKey,
        string $relatedPivotKey,
        string $parentKey,
        Hacklar\Column<T> $relatedKey,
        (function(\HackCompat\RawRow, bool): TPivot) $pivot,
        ?string $relation = null,
        ?string $morphClass = null,
    ): Relations\MorphToMany<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        T,
        TPivot,
    > {
        return $this->morphToMany(
            $query,
            $name,
            $table,
            $foreignPivotKey,
            $relatedPivotKey,
            $parentKey,
            $relatedKey,
            $pivot,
            $relation,
            true,
            $morphClass,
        );
    }

    // A key attribute for a relation, or null while it is unset.
    // Laravel's through(): a has-many-through relation built from this
    // relation and one on its related model, with has().
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function through<
        TIntermediateFields,
        TIntermediate as \HackCompat\Database\EloquentModel,
        TValue,
    >(
        Hacklar\AggregateRelationLabel<
            TModel,
            TIntermediateFields,
            TIntermediate,
            TValue,
        > $relationship,
    ): \Illuminate\Database\Eloquent\PendingHasThroughRelationship<
        TModel,
        TIntermediateFields,
        TIntermediate,
        TValue,
    > {
        $model = $this->modelForRelations();
        invariant(
            $model is \HackCompat\Database\EloquentModel,
            'Expected an Eloquent model',
        );
        return new \Illuminate\Database\Eloquent\PendingHasThroughRelationship(
            $model,
            $this->modelForRelations(),
            $relationship,
        );
    }

    private function relationKey(string $name): ?arraykey {
        $value = $this->getAttributes()[$name] ?? null;
        invariant(
            $value is null || $value is arraykey,
            'Relation key %s must be an array key',
            $name,
        );
        return $value;
    }

    protected vec<string> $touches = vec[];

    public function touches(string $relation): bool {
        return \HH\Lib\C\contains($this->getTouchedRelations(), $relation);
    }

    public function getTouchedRelations(): vec<string> {
        return $this->touches;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setTouchedRelations(vec<string> $touches): this {
        $this->touches = $touches;
        return $this;
    }

    public function getRelations(): dict<string, mixed> {
        return Dict\map($this->relations, $entry ==> $entry['value']);
    }

    protected function queueableRelation(
        string $_name,
    ): ?Hacklar\NamedRelation<TModel> {
        return null;
    }

    protected function queueableRelationModel(mixed $_model): ?TModel {
        return null;
    }

    public function getQueueableRelations(): vec<string> {
        return vec($this->queueableRelationPaths(keyset[]));
    }

    private function queueableRelationPaths(
        keyset<string> $ancestors,
    ): keyset<string> {
        $identity = \spl_object_hash($this) as string;
        if (C\contains($ancestors, $identity)) return keyset[];
        $ancestors[] = $identity;

        $paths = keyset[];
        foreach ($this->relations as $name => $entry) {
            if ($this->queueableRelation($name) is null) continue;
            $paths[] = $name;
            $models = self::queueableRelationModels($entry['value']);
            $first = C\first($models);
            if (!($first is Model<_, _, _, _>)) continue;

            $nested = $first->queueableRelationPaths($ancestors);
            foreach (Vec\drop($models, 1) as $model) {
                if (!($model is Model<_, _, _, _>)) continue;
                $nested = Keyset\intersect(
                    $nested,
                    $model->queueableRelationPaths($ancestors),
                );
                if (C\is_empty($nested)) break;
            }
            foreach ($nested as $child)
                $paths[] = $name.'.'.$child;
        }
        return $paths;
    }

    private static function queueableRelationModels(mixed $value): vec<mixed> {
        if ($value is Hacklar\MorphTarget) $value = $value->relatedModel();
        if ($value is vec<_>) return $value;
        return $value is Model<_, _, _, _> ? vec[$value] : vec[];
    }

    // Each generated model resolves the names to its own typed relation labels.
    protected static async function loadQueueableRelations(
        Hacklar\Executor $db,
        vec<mixed> $models,
        vec<string> $paths,
    ): Awaitable<void> {
        if (C\is_empty($paths)) return;
        $groups = dict[];
        foreach ($models as $model) {
            if (!($model is Model<_, _, _, _>)) continue;
            $class = \get_class($model);
            $groups[$class] ??= vec[];
            $groups[$class][] = $model;
        }
        foreach ($groups as $group) {
            $first = C\first($group);
            if ($first is nonnull)
                await $first->loadQueueableRelationsForType(
                    $db,
                    $group,
                    $paths,
                );
        }
    }

    private async function loadQueueableRelationsForType(
        Hacklar\Executor $db,
        vec<mixed> $models,
        vec<string> $paths,
    ): Awaitable<void> {
        $typed = Vec\filter_nulls(
            Vec\map($models, $model ==> $this->queueableRelationModel($model)),
        );
        $branches = dict[];
        foreach ($paths as $path) {
            $parts = Str\split($path, '.', 2);
            $name = $parts[0];
            $branches[$name] ??= vec[];
            if (C\contains_key($parts, 1)) $branches[$name][] = $parts[1];
        }

        $state = new Hacklar\EagerLoadState(true);
        foreach ($branches as $name => $tails) {
            $label = $this->queueableRelation($name);
            if ($label is null) continue;
            await $state->load($db, $label, $typed);
            if (C\is_empty($tails)) continue;

            $children = vec[];
            foreach ($models as $model) {
                if (!($model is Model<_, _, _, _>)) continue;
                $related = $model->getRelations()[$name] ?? null;
                foreach (self::queueableRelationModels($related) as $child)
                    $children[] = $child;
            }
            await self::loadQueueableRelations($db, $children, $tails);
        }
    }

    public function getRelation<TValue>(
        Hacklar\RelationLabel<TModel, TValue> $relation,
    ): TValue {
        return $relation->read($this->relations[$relation->name()]['value']);
    }

    public function relationLoaded(
        Hacklar\NamedRelation<TModel> $relation,
    ): bool {
        return C\contains_key($this->relations, $relation->name());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent model API. */
    public function setRelation<TValue>(
        Hacklar\RelationLabel<TModel, TValue> $relation,
        TValue $value,
    ): this {
        $this->relations[$relation->name()] =
            shape('relation' => $relation, 'value' => $value);
        return $this;
    }

    /**
     * Laravel's setRelation by name, for relation code that has a name and
     * no label, such as Relation::match(). The name resolves to the model's
     * generated relation label, which decodes the value on getRelation().
     */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent model API. */
    public function setRelationNamed(string $relation, mixed $value): this {
        $label = $this->queueableRelation($relation);
        if ($label is null)
            throw \Illuminate\Database\Eloquent\RelationNotFoundException::make(
                $this,
                $relation,
            );
        $this->relations[$relation] =
            shape('relation' => $label, 'value' => $value);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent model API. */
    public function unsetRelation(Hacklar\NamedRelation<TModel> $relation): this {
        unset($this->relations[$relation->name()]);
        return $this;
    }

    public function unsetRelations(): this {
        $this->relations = dict[];
        return $this;
    }

    public function withoutRelation(
        Hacklar\NamedRelation<TModel> $relations,
    ): this {
        $copy = clone $this;
        return $copy->unsetRelation($relations);
    }

    // Set on models hydrated together, as Laravel's Builder::hydrate does
    // for results with more than one model.
    public bool $preventsLazyLoading = false;
    private static bool $modelsShouldPreventLazyLoading = false;
    private static ?(function(nonnull, string): void)
        $lazyLoadingViolationCallback = null;

    public static function preventLazyLoading(bool $value = true): void {
        self::$modelsShouldPreventLazyLoading = $value;
    }

    public static function preventsLazyLoading(): bool {
        return self::$modelsShouldPreventLazyLoading;
    }

    public static function handleLazyLoadingViolationUsing(
        ?(function(nonnull, string): void) $callback,
    ): void {
        self::$lazyLoadingViolationCallback = $callback;
    }

    protected function handleLazyLoadingViolation(string $relation): void {
        $callback = self::$lazyLoadingViolationCallback;
        if ($callback is nonnull) {
            $callback($this, $relation);
            return;
        }
        throw new \Illuminate\Database\LazyLoadingViolationException(
            $this,
            $relation,
        );
    }

    public function isRelation(string $key): bool {
        return $this->queueableRelation($key) is nonnull;
    }

    public function withoutRelations(): this {
        $copy = clone $this;
        return $copy->unsetRelations();
    }

    public async function getRelationValue<TValue>(
        Hacklar\RelationLabel<TModel, TValue> $relation,
    ): Awaitable<TValue> {
        if ($this->relationLoaded($relation))
            return $this->getRelation($relation);
        if ($this->preventsLazyLoading)
            $this->handleLazyLoadingViolation($relation->name());

        $value = await $relation->loadLazily($this->modelForRelations());
        if ($this->relationLoaded($relation))
            return $this->getRelation($relation);

        $this->setRelation($relation, $value);
        return $value;
    }

    public async function load(
        Hacklar\EagerLoad<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations($relations, false);
        return $this;
    }

    public async function loadMissing(
        Hacklar\EagerLoad<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations($relations, true);
        return $this;
    }

    protected async function reloadRelations(): Awaitable<void> {
        await $this->loadRelations(
            Vec\map($this->relations, $entry ==> $entry['relation']),
            false,
        );
    }

    private async function loadRelations(
        vec<Hacklar\EagerLoad<TModel>> $relations,
        bool $missing,
    ): Awaitable<void> {
        $state = new Hacklar\EagerLoadState($missing);
        $models = vec[$this->modelForRelations()];
        $db = $this->getConnection();
        await $state->loadSelections($db, $models, $relations);
    }
}
