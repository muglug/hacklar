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
        TRelatedQuery $related,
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
        return $this->newHasOneThrough(
            $related,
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
        TRelatedQuery $related,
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
        return $this->newHasManyThrough(
            $related,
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
        return $this->newBelongsToMany(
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
        return $this->newMorphToMany(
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

    /**
     * Laravel's hasOne, hasMany, morphOne, morphMany, belongsTo and morphTo,
     * with its protected new* factories. As with the builders above, the
     * caller passes the related query and typed key column; the callbacks
     * read this model's key, and make, associate and save related models,
     * which Laravel does through attribute magic.
     */
    public function hasOne<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
    >(
        TRelatedQuery $related,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\HasOne<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return $this->newHasOne(
            $related,
            $this->modelForRelations(),
            $foreignKey,
            $localKey,
            $parentKey,
            $newRelated,
            $associate,
            $persist,
        );
    }

    protected function newHasOne<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $parent,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\HasOne<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return new Relations\HasOne<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            TKey,
            TCreate,
        >(
            $query,
            $parent,
            $foreignKey,
            $localKey,
            $parentKey,
            $newRelated,
            $associate,
            $persist,
        );
    }

    public function hasMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
    >(
        TRelatedQuery $related,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\HasMany<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return $this->newHasMany(
            $related,
            $this->modelForRelations(),
            $foreignKey,
            $localKey,
            $parentKey,
            $newRelated,
            $associate,
            $persist,
        );
    }

    protected function newHasMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $parent,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\HasMany<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return new Relations\HasMany<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            TKey,
            TCreate,
        >(
            $query,
            $parent,
            $foreignKey,
            $localKey,
            $parentKey,
            $newRelated,
            $associate,
            $persist,
        );
    }

    public function morphOne<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
    >(
        TRelatedQuery $query,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        string $morphType,
        string $morphClass,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\MorphOne<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return $this->newMorphOne(
            $query,
            $this->modelForRelations(),
            $foreignKey,
            $localKey,
            $parentKey,
            $morphType,
            $morphClass,
            $newRelated,
            $associate,
            $persist,
        );
    }

    protected function newMorphOne<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $parent,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        string $morphType,
        string $morphClass,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\MorphOne<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return new Relations\MorphOne<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            TKey,
            TCreate,
        >(
            $query,
            $parent,
            $foreignKey,
            $localKey,
            $parentKey,
            $morphType,
            $morphClass,
            $newRelated,
            $associate,
            $persist,
        );
    }

    public function morphMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
    >(
        TRelatedQuery $query,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        string $morphType,
        string $morphClass,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\MorphMany<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return $this->newMorphMany(
            $query,
            $this->modelForRelations(),
            $foreignKey,
            $localKey,
            $parentKey,
            $morphType,
            $morphClass,
            $newRelated,
            $associate,
            $persist,
        );
    }

    protected function newMorphMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as ?arraykey,
        TCreate,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $parent,
        Hacklar\Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        string $morphType,
        string $morphClass,
        ?(function(TCreate): TRelated) $newRelated,
        (function(TRelated): void) $associate,
        (function(TRelated): Awaitable<bool>) $persist,
    ): Relations\MorphMany<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        TKey,
        TCreate,
    > {
        return new Relations\MorphMany<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            TKey,
            TCreate,
        >(
            $query,
            $parent,
            $foreignKey,
            $localKey,
            $parentKey,
            $morphType,
            $morphClass,
            $newRelated,
            $associate,
            $persist,
        );
    }

    public function belongsTo<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as arraykey,
    >(
        TRelatedQuery $related,
        string $foreignKey,
        Hacklar\Column<TKey> $ownerKey,
        string $relation,
        (function(): ?TKey) $foreignKeyFromChild,
        (function(?TRelated): void) $setOwner,
    ): Relations\BelongsTo<
        TRelatedFields,
        TRelated,
        TModel,
        TRelatedQuery,
        TKey,
    > {
        return $this->newBelongsTo(
            $related,
            $this->modelForRelations(),
            $foreignKey,
            $ownerKey,
            $relation,
            $foreignKeyFromChild,
            $setOwner,
        );
    }

    protected function newBelongsTo<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as arraykey,
        TChild,
    >(
        TRelatedQuery $query,
        TChild $child,
        string $foreignKey,
        Hacklar\Column<TKey> $ownerKey,
        string $relation,
        (function(): ?TKey) $foreignKeyFromChild,
        (function(?TRelated): void) $setOwner,
    ): Relations\BelongsTo<
        TRelatedFields,
        TRelated,
        TChild,
        TRelatedQuery,
        TKey,
    > {
        return new Relations\BelongsTo<
            TRelatedFields,
            TRelated,
            TChild,
            TRelatedQuery,
            TKey,
        >(
            $query,
            $child,
            $foreignKey,
            $ownerKey,
            $relation,
            $foreignKeyFromChild,
            $setOwner,
        );
    }

    // $query is this model's own query, as Laravel's morphTo builds from it.
    public function morphTo<
        TFields,
        TQuery as Builder<TFields, TModel>,
        TKey as arraykey,
        TTarget,
        TConstraints,
        TCounts,
    >(
        TQuery $query,
        string $foreignKey,
        dict<string, string> $ownerKeys,
        string $morphType,
        string $relationName,
        (function(TModel): (?string, ?TKey)) $referenceOf,
        (function(?TTarget): (?string, ?TKey)) $keysOf,
        (function(
            Relations\MorphTo<
                TFields,
                TModel,
                TQuery,
                TKey,
                TTarget,
                TConstraints,
                TCounts,
            >,
            string,
            TKey,
        ): Awaitable<?TTarget>) $find,
        (function(
            Relations\MorphTo<
                TFields,
                TModel,
                TQuery,
                TKey,
                TTarget,
                TConstraints,
                TCounts,
            >,
            vec<TModel>,
        ): Awaitable<vec<?TTarget>>) $load,
        (function(TModel, ?TTarget): void) $setRelation,
        (function(string): \HackCompat\Database\EloquentModel) $createModel,
        ?(function(TTarget): void) $assign = null,
        ?(function(): void) $clear = null,
    ): Relations\MorphTo<
        TFields,
        TModel,
        TQuery,
        TKey,
        TTarget,
        TConstraints,
        TCounts,
    > {
        return $this->newMorphTo(
            $query,
            $this->modelForRelations(),
            $foreignKey,
            $ownerKeys,
            $morphType,
            $relationName,
            $referenceOf,
            $keysOf,
            $find,
            $load,
            $setRelation,
            $createModel,
            $assign,
            $clear,
        );
    }

    protected function newMorphTo<
        TFields,
        TParent,
        TQuery as Builder<TFields, TParent>,
        TKey as arraykey,
        TTarget,
        TConstraints,
        TCounts,
    >(
        TQuery $query,
        TParent $parent,
        string $foreignKey,
        dict<string, string> $ownerKeys,
        string $morphType,
        string $relationName,
        (function(TParent): (?string, ?TKey)) $referenceOf,
        (function(?TTarget): (?string, ?TKey)) $keysOf,
        (function(
            Relations\MorphTo<
                TFields,
                TParent,
                TQuery,
                TKey,
                TTarget,
                TConstraints,
                TCounts,
            >,
            string,
            TKey,
        ): Awaitable<?TTarget>) $find,
        (function(
            Relations\MorphTo<
                TFields,
                TParent,
                TQuery,
                TKey,
                TTarget,
                TConstraints,
                TCounts,
            >,
            vec<TParent>,
        ): Awaitable<vec<?TTarget>>) $load,
        (function(TParent, ?TTarget): void) $setRelation,
        (function(string): \HackCompat\Database\EloquentModel) $createModel,
        ?(function(TTarget): void) $assign = null,
        ?(function(): void) $clear = null,
    ): Relations\MorphTo<
        TFields,
        TParent,
        TQuery,
        TKey,
        TTarget,
        TConstraints,
        TCounts,
    > {
        return new Relations\MorphTo<
            TFields,
            TParent,
            TQuery,
            TKey,
            TTarget,
            TConstraints,
            TCounts,
        >(
            $query,
            $parent,
            $foreignKey,
            $ownerKeys,
            $morphType,
            $relationName,
            $referenceOf,
            $keysOf,
            $find,
            $load,
            $setRelation,
            $createModel,
            $assign,
            $clear,
        );
    }

    protected function newHasOneThrough<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as arraykey,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $farParent,
        string $throughParent,
        string $firstKey,
        Hacklar\Column<TKey> $secondKey,
        string $localKey,
        string $secondLocalKey,
        (function(): ?arraykey) $farParentKey,
    ): Relations\HasOneThrough<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        TKey,
    > {
        return new Relations\HasOneThrough<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            TKey,
        >(
            $query,
            $farParent,
            $throughParent,
            $firstKey,
            $secondKey,
            $localKey,
            $secondLocalKey,
            $farParentKey,
        );
    }

    protected function newHasManyThrough<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        TKey as arraykey,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $farParent,
        string $throughParent,
        string $firstKey,
        Hacklar\Column<TKey> $secondKey,
        string $localKey,
        string $secondLocalKey,
        (function(): ?arraykey) $farParentKey,
    ): Relations\HasManyThrough<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        TKey,
    > {
        return new Relations\HasManyThrough<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            TKey,
        >(
            $query,
            $farParent,
            $throughParent,
            $firstKey,
            $secondKey,
            $localKey,
            $secondLocalKey,
            $farParentKey,
        );
    }

    protected function newBelongsToMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        T as arraykey,
        TPivot,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $parent,
        string $table,
        string $foreignPivotKey,
        string $relatedPivotKey,
        string $parentKey,
        Hacklar\Column<T> $relatedKey,
        (function(): ?arraykey) $parentKeyValue,
        (function(\HackCompat\RawRow, bool): TPivot) $pivot,
        ?string $relation = null,
    ): Relations\BelongsToMany<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        T,
        TPivot,
    > {
        return new Relations\BelongsToMany<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            T,
            TPivot,
        >(
            $query,
            $parent,
            $table,
            $foreignPivotKey,
            $relatedPivotKey,
            $parentKey,
            $relatedKey,
            $parentKeyValue,
            $pivot,
            $relation,
        );
    }

    protected function newMorphToMany<
        TRelatedFields,
        TRelated,
        TRelatedQuery as Builder<TRelatedFields, TRelated>,
        T as arraykey,
        TPivot,
        TParent,
    >(
        TRelatedQuery $query,
        TParent $parent,
        string $morphType,
        string $morphClass,
        string $table,
        string $foreignPivotKey,
        string $relatedPivotKey,
        string $parentKey,
        Hacklar\Column<T> $relatedKey,
        (function(): ?arraykey) $parentKeyValue,
        (function(\HackCompat\RawRow, bool): TPivot) $pivot,
        ?string $relation = null,
        bool $inverse = false,
    ): Relations\MorphToMany<
        TRelatedFields,
        TRelated,
        TParent,
        TRelatedQuery,
        T,
        TPivot,
    > {
        return new Relations\MorphToMany<
            TRelatedFields,
            TRelated,
            TParent,
            TRelatedQuery,
            T,
            TPivot,
        >(
            $query,
            $parent,
            $morphType,
            $morphClass,
            $table,
            $foreignPivotKey,
            $relatedPivotKey,
            $parentKey,
            $relatedKey,
            $parentKeyValue,
            $pivot,
            $relation,
            $inverse,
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

    // Laravel's initializeHasRelationships reads the Touches attribute into
    // $touches; generated models declare touched relations directly.
    public function initializeHasRelationships(): void {}

    // Laravel's joiningTable: the conventional pivot table name for this
    // model and the related class, the snake-cased class base names in
    // alphabetical order.
    public function joiningTable(string $related): string {
        $segments = vec[
            Str\lowercase(
                \Illuminate\Support\Str::snake(self::classBaseName($related)),
            ),
            Str\lowercase($this->joiningTableSegment()),
        ];
        return Str\join(Vec\sort($segments), '_');
    }

    public function joiningTableSegment(): string {
        return
            \Illuminate\Support\Str::snake(self::classBaseName(nameof static));
    }

    private static function classBaseName(string $class): string {
        $parts = Str\split($class, '\\');
        return $parts[C\count($parts) - 1];
    }

    // The class a morph type names: the morph map's class for an alias, or
    // the type itself.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function getActualClassNameForMorph(string $class): string {
        $mapped =
            \Illuminate\Database\Eloquent\Relations\Relation::getMorphedModel(
                $class,
            );
        if ($mapped is nonnull) return $mapped;
        if (
            \Illuminate\Database\Eloquent\Relations\Relation::requiresMorphMap()
        )
            throw new \Illuminate\Database\ClassMorphViolationException($class);
        return $class;
    }

    // Laravel's getMorphs: the morph type and id column names.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getMorphs(
        string $name,
        ?string $type,
        ?string $id,
    ): (string, string) {
        return tuple($type ?? $name.'_type', $id ?? $name.'_id');
    }

    /*
     * Relationship autoloading. Laravel keeps a callback taking the relation
     * path and the models; the typed relations here load by name, so the
     * callback takes the relation name, which the collection that set it
     * loads for all of its models.
     */
    private ?(function(string): Awaitable<void>) $relationAutoloadCallback =
        null;
    private ?string $relationAutoloadContext = null;

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function autoloadRelationsUsing(
        (function(string): Awaitable<void>) $callback,
        ?string $context = null,
    ): this {
        // A model reached again from the same collection keeps its callback.
        if ($context is nonnull && $context === $this->relationAutoloadContext)
            return $this;
        $this->relationAutoloadCallback = $callback;
        $this->relationAutoloadContext = $context;
        return $this;
    }

    public function hasRelationAutoloadCallback(): bool {
        return $this->relationAutoloadCallback is nonnull;
    }

    // Laravel's withRelationshipAutoloading: lazy relation reads on this
    // model load the relation through autoloading.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withRelationshipAutoloading(): this {
        (
            new \Illuminate\Database\Eloquent\Collection(
                vec[$this->modelForAutoloading()],
            )
        )->withRelationshipAutoloading();
        return $this;
    }

    private function modelForAutoloading(): \HackCompat\Database\EloquentModel {
        invariant(
            $this is \HackCompat\Database\EloquentModel,
            'Relationship autoloading needs an Eloquent model',
        );
        return $this;
    }

    // Runs the autoload callback for the relation and reports whether the
    // relation is now loaded.
    protected async function attemptToAutoloadRelation(
        string $key,
    ): Awaitable<bool> {
        if (!$this->hasRelationAutoloadCallback()) return false;
        await $this->invokeRelationAutoloadCallbackFor($key);
        return C\contains_key($this->relations, $key);
    }

    protected async function invokeRelationAutoloadCallbackFor(
        string $key,
    ): Awaitable<void> {
        $callback = $this->relationAutoloadCallback;
        if ($callback is nonnull) await $callback($key);
    }

    // Laravel's propagateRelationAutoloadCallbackToRelation: the related
    // models loaded for the relation autoload their own relations, together.
    protected function propagateRelationAutoloadCallbackToRelation(
        string $key,
        mixed $models,
    ): void {
        if (!$this->hasRelationAutoloadCallback()) return;
        $children = vec[];
        foreach (self::queueableRelationModels($models) as $child) {
            if ($child is \HackCompat\Database\EloquentModel)
                $children[] = $child;
        }
        if (!C\is_empty($children))
            (new \Illuminate\Database\Eloquent\Collection($children))
                ->withRelationshipAutoloading();
    }

    // Loads the dotted relation paths on the models that are not loaded
    // yet, grouping the models by class; Hack's typed stand-in for the
    // relation-name loading Laravel's collections do. The related models of
    // autoloading models then autoload too.
    public async function loadMissingRelationPaths(
        vec<mixed> $models,
        vec<string> $paths,
    ): Awaitable<void> {
        await static::loadQueueableRelations(
            $this->getConnection(),
            $models,
            $paths,
        );
        foreach ($paths as $path) {
            $name = Str\split($path, '.', 2)[0];
            $related = vec[];
            foreach ($models as $model) {
                if (
                    !($model is Model<_, _, _, _>) ||
                    !$model->hasRelationAutoloadCallback()
                )
                    continue;
                foreach (
                    self::queueableRelationModels(
                        $model->getRelations()[$name] ?? null,
                    ) as $child
                )
                    $related[] = $child;
            }
            $this->propagateRelationAutoloadCallbackToRelation($name, $related);
        }
    }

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

    public function relationLoaded(Hacklar\NamedRelation<TModel> $key): bool {
        return C\contains_key($this->relations, $key->name());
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

    // Laravel's setRelations: replaces the loaded relations, by name.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setRelations(dict<string, mixed> $relations): this {
        $this->relations = dict[];
        foreach ($relations as $name => $value)
            $this->setRelationNamed($name, $value);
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

    protected function handleLazyLoadingViolation(string $key): void {
        $callback = self::$lazyLoadingViolationCallback;
        if ($callback is nonnull) {
            $callback($this, $key);
            return;
        }
        throw
            new \Illuminate\Database\LazyLoadingViolationException($this, $key);
    }

    public function isRelation(string $key): bool {
        return $this->queueableRelation($key) is nonnull;
    }

    public function withoutRelations(): this {
        $copy = clone $this;
        return $copy->unsetRelations();
    }

    public async function getRelationValue<TValue>(
        Hacklar\RelationLabel<TModel, TValue> $key,
    ): Awaitable<TValue> {
        if ($this->relationLoaded($key))
            return $this->getRelation($key);
        if (await $this->attemptToAutoloadRelation($key->name()))
            return $this->getRelation($key);
        if ($this->preventsLazyLoading)
            $this->handleLazyLoadingViolation($key->name());

        $value = await $key->loadLazily($this->modelForRelations());
        if ($this->relationLoaded($key))
            return $this->getRelation($key);

        $this->setRelation($key, $value);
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
