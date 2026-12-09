namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, Sql};

/**
 * A relation to models reached through an intermediate table.
 *
 * Laravel joins the intermediate model's table and keeps that model as the
 * relation's parent. Models here have no untyped instance for the
 * intermediate row, so the relation names the intermediate table and
 * constrains the related query with a key subquery over it, as
 * BelongsToMany does over its pivot table. getParent() and getFarParent()
 * both return the declaring model; getThroughTable() names the
 * intermediate table. The keys keep Laravel's names: the first key is the
 * intermediate column holding the far parent's local key, the second key
 * is the related column holding the intermediate table's second local key.
 */
abstract class HasOneOrManyThrough<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as ?arraykey,
    TResult,
> extends Relation<TFields, TModel, TRelations, TParent, TQuery, TResult> {
    use Concerns\InteractsWithDictionary;

    public function __construct(
        TQuery $query,
        TParent $farParent,
        protected string $throughTable,
        protected string $firstKey,
        protected Column<TKey> $secondKey,
        protected string $localKey,
        protected string $secondLocalKey,
        protected (function(): ?arraykey) $farParentKey,
        bool $constrain = true,
        // A condition on the intermediate rows, such as a morph local
        // relation's type column, which Laravel's join applies.
        protected ?Sql $throughConstraint = null,
    ) {
        parent::__construct($query, $farParent);
        if ($constrain) $this->addConstraints();
    }

    public function addConstraints(): void {
        if (!static::$constraints) return;
        $this->query->whereRaw(
            $this->throughKeys(
                Sql::compare(
                    $this->firstKey,
                    Comparison::EQ,
                    $this->getParentKey(),
                ),
            ),
        );
    }

    // The related column in the intermediate keys of the matching rows.
    private function throughKeys(Sql $through): Sql {
        $constraint = $this->throughConstraint;
        return Sql::column($this->relatedTable(), $this->secondKey->name())
            ->then(Sql::raw(' IN (SELECT '))
            ->then(Sql::identifier($this->secondLocalKey))
            ->then(Sql::raw(' FROM '))
            ->then(Sql::identifier($this->throughTable))
            ->then(Sql::raw(' WHERE '))
            ->then($through)
            ->then(Sql::raw(' AND '))
            ->then(Sql::compare($this->firstKey, Comparison::NE, null))
            ->then(
                $constraint is null
                    ? Sql::raw('')
                    : Sql::raw(' AND ')->then($constraint->parens()),
            )
            ->then(Sql::raw(')'));
    }

    private vec<arraykey> $eagerKeys = vec[];
    private dict<arraykey, vec<arraykey>> $throughDictionary = dict[];

    /**
     * Laravel joins the intermediate table and selects its first key with
     * each related row. The related rows here are selected by a key
     * subquery, so getEager() also reads the intermediate rows of the eager
     * parents, which match() uses to group the related models.
     */
    public function addEagerConstraints(vec<TParent> $models): void {
        $this->eagerKeys = $this->getKeys($models, $this->localKey);
        $this->query->whereRaw(
            $this->throughKeys(self::inList($this->firstKey, $this->eagerKeys)),
        );
        if (C\is_empty($this->eagerKeys))
            $this->query->whereRaw(Sql::raw('0 = 1'));
    }

    <<__Override>>
    public async function getEager(): Awaitable<vec<TModel>> {
        $results = await parent::getEager();
        $this->throughDictionary = dict[];
        if (C\is_empty($results)) return $results;
        $through = (
            new \HackCompat\Database\ReportQuery(
                $this->throughTable,
                vec[
                    Sql::identifier($this->firstKey),
                    Sql::identifier($this->secondLocalKey),
                ],
            )
        )
            ->where(self::inList($this->firstKey, $this->eagerKeys));
        if ($this->throughConstraint is nonnull)
            $through = $through->where($this->throughConstraint);
        $rows = await $through->get($this->query->getConnection());
        foreach ($rows as $row) {
            $first = $row[$this->firstKey] ?? null;
            $second = $row[$this->secondLocalKey] ?? null;
            if ($first is null || $second is null) continue;
            $secondKey = $this->getDictionaryKey($second);
            $this->throughDictionary[$secondKey] ??= vec[];
            $this->throughDictionary[$secondKey][] =
                $this->getDictionaryKey($first);
        }
        return $results;
    }

    // The related models of each far parent key, from getEager()'s
    // intermediate rows.
    private function buildFarParentDictionary(
        vec<TModel> $results,
    ): dict<arraykey, vec<TModel>> {
        $dictionary = dict[];
        foreach ($this->buildDictionary($results) as $second => $models) {
            foreach ($this->throughDictionary[$second] ?? vec[] as $far) {
                $dictionary[$far] ??= vec[];
                foreach ($models as $model)
                    $dictionary[$far][] = $model;
            }
        }
        return $dictionary;
    }

    protected function matchThrough(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
        bool $one,
    ): vec<TParent> {
        $dictionary = $this->buildFarParentDictionary($results);
        foreach ($models as $model) {
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected a parent Eloquent model',
            );
            $value = $model->getAttributes()[$this->localKey] ?? null;
            if ($value is null) continue;
            $related = $dictionary[$this->getDictionaryKey($value)] ?? null;
            if ($related is null) continue;
            self::setRelationOn(
                $model,
                $relation,
                $one ? C\first($related) : $related,
            );
        }
        return $models;
    }

    public function getExistenceCompareKey(): string {
        return $this->getQualifiedFirstKeyName();
    }

    // Related rows reached through intermediate rows that point at the
    // parent query's row.
    <<__Override>>
    public function getRelationExistenceQuery<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        if ($columns is nonnull) $query->selectRaw($columns);
        return $query->whereRaw(
            $this->throughKeys(
                self::qualified($this->getQualifiedFirstKeyName())
                    ->then(Sql::raw(' = '))
                    ->then(self::qualified($this->getQualifiedLocalKeyName())),
            ),
        );
    }

    // The intermediate table has no model or soft-delete scope here, so
    // there are no trashed intermediate rows to include.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withTrashedParents(): this {
        return $this;
    }

    // The far parent's local key value.
    public function getParentKey(): ?arraykey {
        return ($this->farParentKey)();
    }

    public function getFarParent(): TParent {
        return $this->parent;
    }

    public function getThroughTable(): string {
        return $this->throughTable;
    }

    /**
     * Laravel's intermediate model may soft delete; an intermediate table
     * has no model scope here, so it never does.
     */
    public function throughParentSoftDeletes(): bool {
        return false;
    }

    // The intermediate column the related rows point at.
    <<__Override>>
    public function getQualifiedParentKeyName(): string {
        return $this->throughTable.'.'.$this->secondLocalKey;
    }

    public function getQualifiedFarKeyName(): string {
        return $this->getQualifiedForeignKeyName();
    }

    public function getFirstKeyName(): string {
        return $this->firstKey;
    }

    public function getQualifiedFirstKeyName(): string {
        return $this->throughTable.'.'.$this->firstKey;
    }

    public function getForeignKeyName(): string {
        return $this->secondKey->name();
    }

    public function getQualifiedForeignKeyName(): string {
        return $this->relatedTable().'.'.$this->secondKey->name();
    }

    public function getLocalKeyName(): string {
        return $this->localKey;
    }

    public function getQualifiedLocalKeyName(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getTable().'.'.$this->localKey;
    }

    public function getSecondLocalKeyName(): string {
        return $this->secondLocalKey;
    }

    // The primary keys of the related models.
    public async function allRelatedIds(): Awaitable<vec<mixed>> {
        return Vec\map(
            await $this->get(),
            $model ==> {
                invariant(
                    $model is Model<_, _, _, _, _>,
                    'Expected a related Eloquent model',
                );
                return $model->getKey();
            },
        );
    }

    // The related models grouped by the dictionary key of their second key.
    protected function buildDictionary(
        vec<TModel> $results,
    ): dict<arraykey, vec<TModel>> {
        $dictionary = dict[];
        $name = $this->secondKey->name();
        foreach ($results as $result) {
            invariant(
                $result is Model<_, _, _, _, _>,
                'Expected a related Eloquent model',
            );
            $key = $this->getDictionaryKey(
                $result->getAttributes()[$name] ?? null,
            );
            $dictionary[$key] ??= vec[];
            $dictionary[$key][] = $result;
        }
        return $dictionary;
    }

    protected function relatedTable(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable();
    }

    // Laravel forwards make() and the create methods to the related query:
    // the related model is made from the typed row alone, without the
    // intermediate keys, which the intermediate row holds.

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function make<TInsert, TUpdate>(TInsert $attributes): TModel
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::throughRows<TInsert, TUpdate>($this->query)->make(
            $attributes,
        );
    }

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
        return self::throughRows<TInsert, TUpdate>($this->query)->create(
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
        return self::throughRows<TInsert, TUpdate>($this->query)->createQuietly(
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
        return self::throughRows<TInsert, TUpdate>($this->query)->forceCreate(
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
        return self::throughRows<TInsert, TUpdate>($this->query)
            ->forceCreateQuietly($attributes);
    }

    // Laravel's firstOrNew(): the first related model matching the
    // attributes within the relation, or a new, unsaved instance of the
    // related model with the attributes and values. The far parent's keys
    // are not set, as in Laravel.
    public function firstOrNew<TInsert, TUpdate>(
        TInsert $attributes,
        ?TUpdate $values = null,
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::throughRows<TInsert, TUpdate>(clone $this->query)
            ->firstOrNew($attributes, $values);
    }

    public function firstOrCreate<TInsert, TUpdate>(
        TInsert $attributes,
        ?TUpdate $values = null,
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::throughRows<TInsert, TUpdate>(clone $this->query)
            ->firstOrCreate($attributes, $values);
    }

    // Laravel's createOrFirst(): insert the related row, and on a unique
    // constraint violation read the matching row within the relation.
    public function createOrFirst<TInsert, TUpdate>(
        TInsert $attributes,
        ?TUpdate $values = null,
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::throughRows<TInsert, TUpdate>(clone $this->query)
            ->createOrFirst($attributes, $values);
    }

    public function updateOrCreate<TInsert, TUpdate>(
        TInsert $attributes,
        TUpdate $values,
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::throughRows<TInsert, TUpdate>(clone $this->query)
            ->updateOrCreate($attributes, $values);
    }

    private static function throughRows<TInsert, TUpdate>(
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

    // Laravel's restoreOrCreate(): the matching related model, trashed or
    // not, or a new one, restored. The related query must soft delete.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function restoreOrCreate<TInsert, TUpdate>(
        TInsert $attributes,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $values = null,
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        >,
        TQuery as \HackCompat\Database\SoftDeletingQuery,
        TModel as \HackCompat\Database\Restorable {
        self::includeTrashed($this->query);
        $instance =
            await $this->firstOrCreate<TInsert, TUpdate>($attributes, $values);
        await $instance->restore();
        return $instance;
    }

    // Laravel's createOrRestore(): a new related model, or the trashed or
    // live one that conflicts with it, restored.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function createOrRestore<TInsert, TUpdate>(
        TInsert $attributes,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $values = null,
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        >,
        TQuery as \HackCompat\Database\SoftDeletingQuery,
        TModel as \HackCompat\Database\Restorable {
        self::includeTrashed($this->query);
        $instance =
            await $this->createOrFirst<TInsert, TUpdate>($attributes, $values);
        await $instance->restore();
        return $instance;
    }

    private static function includeTrashed(
        \HackCompat\Database\SoftDeletingQuery $query,
    ): void {
        $query->withTrashed();
    }
}
