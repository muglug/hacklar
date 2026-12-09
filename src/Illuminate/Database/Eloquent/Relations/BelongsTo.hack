namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, Sql};

final class BelongsTo<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as arraykey,
> extends Relation<TFields, TModel, TRelations, TParent, TQuery, ?TModel> {
    use Concerns\ComparesRelatedModels<TModel>;
    use Concerns\InteractsWithDictionary;
    use Concerns\SupportsDefaultModels<TModel, TParent>;

    public function __construct(
        TQuery $query,
        TParent $child,
        private string $foreignKey,
        private Column<TKey> $ownerKey,
        private string $relationName,
        private (function(): ?TKey) $foreignKeyFromChild,
        private (function(?TModel): void) $setOwner,
    ) {
        parent::__construct($query, $child);
        $this->addConstraints();
    }

    public function addConstraints(): void {
        if (!static::$constraints) return;
        // Qualified with the related table, as Laravel does, so a global
        // scope that joins another table keeps the key unambiguous.
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        $key = Sql::column($related->getTable(), $this->getOwnerKeyName());
        $value = $this->getParentKey();
        $this->query->whereRaw(
            $value is null
                ? $key->then(Sql::raw(' IS NULL'))
                : $key->then(Sql::raw(' = '))->then(Sql::value($value)),
        );
    }

    public function addEagerConstraints(vec<TParent> $models): void {
        $this->whereInEager(
            $this->whereInMethod($this->getRelated(), $this->getOwnerKeyName()),
            $this->getQualifiedOwnerKeyName(),
            $this->getEagerModelKeys($models),
        );
    }

    // The children's foreign key values, unique and sorted.
    protected function getEagerModelKeys(vec<TParent> $models): vec<arraykey> {
        $keys = keyset[];
        foreach ($models as $model) {
            $value = $this->getForeignKeyFrom($model);
            if ($value is nonnull) $keys[] = $this->getDictionaryKey($value);
        }
        return Vec\sort(vec($keys));
    }

    protected function getForeignKeyFrom(TParent $model): mixed {
        invariant(
            $model is Model<_, _, _, _, _>,
            'Expected a child Eloquent model',
        );
        return $model->getAttributes()[$this->foreignKey] ?? null;
    }

    public function initRelation(
        vec<TParent> $models,
        string $relation,
    ): vec<TParent> {
        foreach ($models as $model)
            self::setRelationOn(
                $model,
                $relation,
                $this->getDefaultFor($model),
            );
        return $models;
    }

    // Set each child's owner from the results, keyed by the owner key.
    public function match(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        $dictionary = dict[];
        foreach ($results as $result) {
            $value = $this->getRelatedKeyFrom($result);
            if ($value is nonnull)
                $dictionary[$this->getDictionaryKey($value)] = $result;
        }
        foreach ($models as $model) {
            $value = $this->getForeignKeyFrom($model);
            if ($value is null) continue;
            $key = $this->getDictionaryKey($value);
            if (C\contains_key($dictionary, $key))
                self::setRelationOn($model, $relation, $dictionary[$key]);
        }
        return $models;
    }

    // Laravel compares the child's foreign key with the owner key.
    <<__Override>>
    public function getRelationExistenceQuery<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        $child = $this->parent;
        $related = $this->getRelated();
        invariant(
            $child is Model<_, _, _, _, _> && $related is Model<_, _, _, _, _>,
            'Expected Eloquent models',
        );
        if ($child->getTable() === $related->getTable())
            return $this->getRelationExistenceQueryForSelfRelation(
                $query,
                $parentQuery,
                $columns,
            );
        if ($columns is nonnull) $query->selectRaw($columns);
        return $query->whereRaw(
            self::qualified($this->getQualifiedForeignKeyName())
                ->then(Sql::raw(' = '))
                ->then(self::qualified($this->getQualifiedOwnerKeyName())),
        );
    }

    // The related table under a unique alias, for a relation to its own
    // table.
    public function getRelationExistenceQueryForSelfRelation<TParentFields>(
        TQuery $query,
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        if ($columns is nonnull) $query->selectRaw($columns);
        $hash = static::getRelationCountHash();
        return $query->from($hash)
            ->whereRaw(
                Sql::column($hash, $this->getOwnerKeyName())
                    ->then(Sql::raw(' = '))
                    ->then(
                        self::qualified($this->getQualifiedForeignKeyName()),
                    ),
            );
    }

    public function getExistenceCompareKey(): string {
        return $this->getQualifiedOwnerKeyName();
    }

    // Whether the owner key is an auto-incrementing integer.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function relationHasIncrementingId(): bool {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getIncrementing() &&
            C\contains(vec['int', 'integer'], $related->getKeyType());
    }

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null)
            return $this->getDefaultFor($this->parent);
        return await $this->first() ?? $this->getDefaultFor($this->parent);
    }

    protected function newRelatedInstanceFor(TParent $parent): TModel {
        return $this->query->newModelInstance();
    }

    protected function getRelatedKeyFrom(TModel $model): mixed {
        invariant(
            $model is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $model->getAttributes()[$this->getOwnerKeyName()] ?? null;
    }

    public function getChild(): TParent {
        return $this->parent;
    }

    public function getForeignKeyName(): string {
        return $this->foreignKey;
    }

    public function getParentKey(): ?TKey {
        return ($this->foreignKeyFromChild)();
    }

    public function getOwnerKeyName(): string {
        return $this->ownerKey->name();
    }

    public function getRelationName(): string {
        return $this->relationName;
    }

    public function getQualifiedForeignKeyName(): string {
        $child = $this->parent;
        invariant(
            $child is Model<_, _, _, _, _>,
            'Expected a child Eloquent model',
        );
        return $child->getTable().'.'.$this->foreignKey;
    }

    public function getQualifiedOwnerKeyName(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable().'.'.$this->getOwnerKeyName();
    }

    // The generated callback sets the child's foreign key and caches the
    // relation, as Laravel's associate does with setAttribute and setRelation.
    public function associate(TModel $model): TParent {
        ($this->setOwner)($model);
        return $this->parent;
    }

    public function dissociate(): TParent {
        ($this->setOwner)(null);
        return $this->parent;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's alias returns the child like dissociate. */
    public function disassociate(): TParent {
        return $this->dissociate();
    }

    // Laravel forwards the create methods to the related query: the
    // related model is created from the typed row and is not associated
    // with the child. make() is left out, as Hakana cannot infer its
    // forwarded return type here.

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function create<TInsert, TUpdate>(TInsert $attributes): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::relatedRows<TInsert, TUpdate>($this->query)->create(
            $attributes,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function createQuietly<TInsert, TUpdate>(TInsert $attributes): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::relatedRows<TInsert, TUpdate>($this->query)->createQuietly(
            $attributes,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forceCreate<TInsert, TUpdate>(TInsert $attributes): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::relatedRows<TInsert, TUpdate>($this->query)->forceCreate(
            $attributes,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forceCreateQuietly<TInsert, TUpdate>(TInsert $attributes): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::relatedRows<TInsert, TUpdate>($this->query)
            ->forceCreateQuietly($attributes);
    }

    private static function relatedRows<TInsert, TUpdate>(
        \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > $query,
    ): \HackCompat\Database\RowWrites<
        TFields,
        TModel,
        TRelations,
        TInsert,
        TUpdate,
    > {
        return $query;
    }
}
