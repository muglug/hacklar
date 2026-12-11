namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, Direction, Sql};

/**
 * A many-to-many relation through a pivot table.
 *
 * Laravel joins the pivot table into the related query. Reads here select
 * related rows by key: the constructor constrains the related query to the
 * keys in the parent's pivot rows, and each pivot filter adds a key
 * subquery over the parent's pivot rows that also match it. Pivot columns
 * are named by string because they are not columns of the related model;
 * related models are not hydrated with a pivot attribute, so withPivot()
 * and as() record the selection for getPivotColumns() and
 * getPivotAccessor() only. The pivot model is the generated model of the
 * pivot table, built by a factory from bin/models; using() replaces that
 * factory, where Laravel names a class to instantiate. Pivot writes take the
 * connection and run in a transaction that locks the parent row.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] MorphToMany extends this relation. */
class BelongsToMany<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    T as arraykey,
    TPivot,
> extends Relation<TFields, TModel, TRelations, TParent, TQuery, vec<TModel>> {
    use Concerns\InteractsWithDictionary;
    use Concerns\InteractsWithPivotTable<T, TPivot>;
    use Concerns\SupportsPivotInverseRelations<TParent, TModel, TPivot>;

    private bool $usesCustomPivot = false;

    private string $accessor = 'pivot';
    private dict<string, \HackCompat\Scalar> $pivotValues = dict[];
    // Pivot filters with whether each joins the previous ones with OR.
    private vec<(Sql, bool)> $pivotWheres = vec[];
    private ?(?string, ?string) $pivotTimestampColumns = null;

    public function __construct(
        TQuery $query,
        TParent $parent,
        protected string $table,
        protected string $foreignPivotKey,
        protected string $relatedPivotKey,
        protected string $parentKey,
        protected Column<T> $relatedKey,
        protected (function(): ?arraykey) $parentKeyValue,
        protected (function(\HackCompat\RawRow, bool): TPivot) $pivotFactory,
        protected ?string $relationName = null,
        bool $constrain = true,
    ) {
        parent::__construct($query, $parent);
        if ($constrain) $this->addConstraints();
    }

    public function addConstraints(): void {
        if (!static::$constraints) return;
        $this->addWhereConstraints();
    }

    // The related keys in the parent's pivot rows.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function addWhereConstraints(): this {
        $this->query->whereRaw($this->relatedKeyIn($this->ownerScope()));
        return $this;
    }

    // The parents' keys while eager loading; null for one parent.
    private ?vec<arraykey> $eagerParentKeys = null;
    // Related keys of each eager parent, from getEager()'s pivot rows.
    private dict<arraykey, vec<arraykey>> $eagerPivots = dict[];

    /**
     * Laravel joins the pivot table and reads each related row's parent
     * from its pivot columns. Related rows here come from a pivot key
     * subquery, so the pivot scope covers every eager parent and
     * getEager() also reads their pivot rows for match().
     */
    public function addEagerConstraints(vec<TParent> $models): void {
        $keys = $this->getKeys($models, $this->parentKey);
        $this->eagerParentKeys = $keys;
        $this->query->whereRaw($this->relatedKeyIn($this->valueScope()));
        if (C\is_empty($keys)) $this->query->whereRaw(Sql::raw('0 = 1'));
    }

    <<__Override>>
    public async function getEager(): Awaitable<vec<TModel>> {
        $results = await parent::getEager();
        $this->eagerPivots = dict[];
        if (C\is_empty($results)) return $results;
        $rows = await (
            new \HackCompat\Database\ReportQuery(
                $this->table,
                vec[
                    Sql::identifier($this->foreignPivotKey),
                    Sql::identifier($this->relatedPivotKey),
                ],
            )
        )
            ->where($this->pivotScope())
            ->get($this->query->getConnection());
        foreach ($rows as $row) {
            $parent = $row[$this->foreignPivotKey] ?? null;
            $related = $row[$this->relatedPivotKey] ?? null;
            if ($parent is null || $related is null) continue;
            $key = $this->getDictionaryKey($parent);
            $this->eagerPivots[$key] ??= vec[];
            $this->eagerPivots[$key][] = $this->getDictionaryKey($related);
        }
        return $results;
    }

    public function initRelation(
        vec<TParent> $models,
        string $relation,
    ): vec<TParent> {
        foreach ($models as $model)
            self::setRelationOn($model, $relation, vec[]);
        return $models;
    }

    public function match(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        $dictionary = $this->buildDictionary($results);
        foreach ($models as $model) {
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected a parent Eloquent model',
            );
            $value = $model->getAttributes()[$this->parentKey] ?? null;
            if ($value is null) continue;
            $key = $this->getDictionaryKey($value);
            if (C\contains_key($dictionary, $key))
                self::setRelationOn($model, $relation, $dictionary[$key]);
        }
        return $models;
    }

    // The related models of each eager parent key.
    protected function buildDictionary(
        vec<TModel> $results,
    ): dict<arraykey, vec<TModel>> {
        $byKey = dict[];
        foreach ($results as $result) {
            invariant(
                $result is Model<_, _, _, _, _>,
                'Expected a related Eloquent model',
            );
            $value =
                $result->getAttributes()[$this->relatedKey->name()] ?? null;
            if ($value is nonnull)
                $byKey[$this->getDictionaryKey($value)] = $result;
        }
        $dictionary = dict[];
        foreach ($this->eagerPivots as $parent => $relatedKeys) {
            foreach ($relatedKeys as $related) {
                $model = $byKey[$related] ?? null;
                if ($model is null) continue;
                $dictionary[$parent] ??= vec[];
                $dictionary[$parent][] = $model;
            }
        }
        return $dictionary;
    }

    /**
     * Related rows whose pivot rows point at the parent query's row. A
     * relation to the parent's own table reads the related table under an
     * alias, as Laravel's self join does.
     */
    <<__Override>>
    public function getRelationExistenceQuery<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        if ($this->parentTable() === $this->relatedTable())
            return $this->getRelationExistenceQueryForSelfJoin(
                $query,
                $parentQuery,
                $columns,
            );
        if ($columns is nonnull) $query->selectRaw($columns);
        return $query->whereRaw(
            $this->relatedKeyIn(
                self::qualified($this->getQualifiedForeignPivotKeyName())
                    ->then(Sql::raw(' = '))
                    ->then(self::qualified($this->getQualifiedParentKeyName())),
            ),
        );
    }

    public function getRelationExistenceQueryForSelfJoin<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        if ($columns is nonnull) $query->selectRaw($columns);
        $hash = $this->getRelationCountHash();
        return $query->from($hash)
            ->whereRaw(
                Sql::column($hash, $this->relatedKey->name())
                    ->then(Sql::raw(' IN (SELECT '))
                    ->then(Sql::identifier($this->relatedPivotKey))
                    ->then(Sql::raw(' FROM '))
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then(self::qualified(
                        $this->getQualifiedForeignPivotKeyName(),
                    ))
                    ->then(Sql::raw(' = '))
                    ->then(self::qualified($this->getQualifiedParentKeyName()))
                    ->then(Sql::raw(')')),
            );
    }

    // The pivot columns as Laravel selects them, aliased with a pivot_
    // prefix.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function aliasedPivotColumns(): vec<string> {
        return Vec\map(
            Vec\unique(Vec\concat(
                vec[$this->foreignPivotKey, $this->relatedPivotKey],
                $this->getPivotColumns(),
            )),
            $column ==> $this->qualifyPivotColumn($column).' as pivot_'.$column,
        );
    }

    // Laravel resolves a pivot model class to its table; the pivot table
    // here is always named.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function resolveTableName(string $table): string {
        return $table;
    }

    // The parent's relation name on the related model, as Laravel guesses
    // it for touching: the parent's plural class basename in camel case.
    protected function guessInverseRelation(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        $basename = C\lastx(Str\split(\get_class($parent), '\\'));
        return \Illuminate\Support\Str::camel(
            \Illuminate\Support\Str::pluralStudly($basename),
        );
    }

    // Whether the related model touches the parent through its inverse.
    protected function touchingParent(): bool {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->touchesNamed($this->guessInverseRelation());
    }

    // Touch the parent and the related models when either side touches.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function touchIfTouching(): Awaitable<void> {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        if ($this->touchingParent()) await $parent->touch();
        $name = $this->relationName;
        if ($name is nonnull && $parent->touchesNamed($name))
            await $this->touch();
    }

    // The query's executor, on which pivot writes open their transaction.
    protected function pivotConnection(): \Illuminate\Database\Connection {
        $db = $this->query->getConnection();
        invariant(
            $db is \Illuminate\Database\Connection,
            'Pivot writes need a database connection',
        );
        return $db;
    }

    // The related query without the relation's constraints, as Laravel's
    // $this->related->newQuery().
    protected function newRelatedQuery(): TQuery {
        return $this->query->newQuery();
    }

    private static function rows<TInsert, TUpdate>(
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

    private static function modelExists(TModel $model): bool {
        invariant(
            $model is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $model->exists;
    }

    private async function attachModel(
        TModel $model,
        dict<string, \HackCompat\Scalar> $joining,
    ): Awaitable<void> {
        invariant(
            $model is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        $key = $this->decodeRelatedKey(
            $model->getAttributes()[$this->relatedKey->name()] ?? null,
        );
        await $this->attach($this->pivotConnection(), keyset[$key], $joining);
    }

    /*
     * Laravel's creation methods take attribute arrays. These take the
     * related query's typed rows, bound through RowWrites as the forwarded
     * builder methods are; pivot writes run on the query's connection.
     * Laravel's $touch argument is left out: relation touches are not
     * ported. The lookups use the generated firstOrNew(), whose new model
     * already carries the attributes and values.
     */
    public function make<TInsert, TUpdate>(TInsert $attributes): TModel
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return self::rows<TInsert, TUpdate>($this->query)->make($attributes);
    }

    // Save a new related model and attach it.
    public async function create<TInsert, TUpdate>(
        TInsert $attributes,
        dict<string, \HackCompat\Scalar> $joining = dict[],
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        $instance = self::rows<TInsert, TUpdate>($this->newRelatedQuery())
            ->make($attributes);
        // The relation query's withAttributes() values, under the given
        // attributes, as Laravel's create() merges them.
        $pending = $this->query->getPendingAttributes();
        if (!C\is_empty($pending) && $instance is Model<_, _, _, _, _>)
            $instance->setRawAttributes(
                Dict\merge($pending, $instance->getAttributes()),
            );
        return await $this->saveAndAttach($instance, $joining);
    }

    // Laravel's createQuietly: create() without model events.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function createQuietly<TInsert, TUpdate>(
        TInsert $attributes,
        dict<string, \HackCompat\Scalar> $joining = dict[],
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return \Hacklar\ModelEventContext::without(
            () ==> $this->create<TInsert, TUpdate>($attributes, $joining),
        );
    }

    // The insert rows are typed, so there is no mass-assignment guard to
    // bypass: the force variants create exactly like create().
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forceCreate<TInsert, TUpdate>(
        TInsert $attributes,
        dict<string, \HackCompat\Scalar> $joining = dict[],
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return $this->create<TInsert, TUpdate>($attributes, $joining);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forceCreateQuietly<TInsert, TUpdate>(
        TInsert $attributes,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, \HackCompat\Scalar> $joining = dict[],
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return $this->createQuietly<TInsert, TUpdate>($attributes, $joining);
    }

    // Laravel's restoreOrCreate: the matching related model, trashed or not,
    // or a new one created and attached, restored. The related query must
    // soft delete.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function restoreOrCreate<TInsert, TUpdate>(
        TInsert $attributes,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $values = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, \HackCompat\Scalar> $joining = dict[],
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
        $instance = await $this->firstOrCreate<TInsert, TUpdate>(
            $attributes,
            $values,
            $joining,
        );
        await $instance->restore();
        return $instance;
    }

    // Laravel's createOrRestore: createOrFirst() including trashed models,
    // then restore.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function createOrRestore<TInsert, TUpdate>(
        TInsert $attributes,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $values = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, \HackCompat\Scalar> $joining = dict[],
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
        $instance = await $this->createOrFirst<TInsert, TUpdate>(
            $attributes,
            null,
            $joining,
        );
        await $instance->restore();
        return $instance;
    }

    private static function includeTrashed(
        \HackCompat\Database\SoftDeletingQuery $query,
    ): void {
        $query->withTrashed();
    }

    private async function saveAndAttach(
        TModel $instance,
        dict<string, \HackCompat\Scalar> $joining,
    ): Awaitable<TModel> {
        invariant(
            $instance is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        await $instance->save();
        await $this->attachModel($instance, $joining);
        return $instance;
    }

    public async function createMany<TInsert, TUpdate>(
        vec<TInsert> $records,
        vec<dict<string, \HackCompat\Scalar>> $joinings = vec[],
    ): Awaitable<vec<TModel>>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        $instances = vec[];
        foreach ($records as $index => $record)
            $instances[] = await $this->create<TInsert, TUpdate>(
                $record,
                $joinings[$index] ?? dict[],
            );
        return $instances;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function createManyQuietly<TInsert, TUpdate>(
        vec<TInsert> $records,
        vec<dict<string, \HackCompat\Scalar>> $joinings = vec[],
    ): Awaitable<vec<TModel>>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return \Hacklar\ModelEventContext::without(
            () ==> $this->createMany<TInsert, TUpdate>($records, $joinings),
        );
    }

    // The related model with the attributes, attached or not, or a new one.
    <<__Override>>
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
        return self::rows<TInsert, TUpdate>($this->newRelatedQuery())
            ->firstOrNew($attributes, $values);
    }

    // The attached model with the attributes; else the related model with
    // them, attached; else a new model, created and attached.
    <<__Override>>
    public async function firstOrCreate<TInsert, TUpdate>(
        TInsert $attributes,
        ?TUpdate $values = null,
        dict<string, \HackCompat\Scalar> $joining = dict[],
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        $instance = await self::rows<TInsert, TUpdate>($this->query->clone())
            ->firstOrNew($attributes, $values);
        if (self::modelExists($instance)) return $instance;
        $instance = await self::rows<TInsert, TUpdate>($this->newRelatedQuery())
            ->firstOrNew($attributes, $values);
        if (!self::modelExists($instance))
            return await $this->createOrFirstModel<TInsert, TUpdate>(
                $instance,
                $attributes,
                $joining,
            );
        try {
            await $this->query->withSavepointIfNeeded(
                () ==> $this->attachModel($instance, $joining),
            );
        } catch (\Illuminate\Database\UniqueConstraintViolationException $_) {
            // Another writer attached it.
        }
        return $instance;
    }

    // Create and attach the model; on a unique violation attach the
    // existing related model, or return the attached one.
    <<__Override>>
    public async function createOrFirst<TInsert, TUpdate>(
        TInsert $attributes,
        ?TUpdate $values = null,
        dict<string, \HackCompat\Scalar> $joining = dict[],
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        return await $this->createOrFirstModel<TInsert, TUpdate>(
            self::rows<TInsert, TUpdate>($this->newRelatedQuery())
                ->makeWith($attributes, $values),
            $attributes,
            $joining,
        );
    }

    private async function createOrFirstModel<TInsert, TUpdate>(
        TModel $instance,
        TInsert $attributes,
        dict<string, \HackCompat\Scalar> $joining,
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        try {
            return await $this->query->withSavepointIfNeeded(
                () ==> $this->saveAndAttach($instance, $joining),
            );
        } catch (\Illuminate\Database\UniqueConstraintViolationException $e) {
            $existing = await self::rows<TInsert, TUpdate>(
                $this->newRelatedQuery()->useWritePdo(),
            )
                ->firstOrNew($attributes);
            if (!self::modelExists($existing)) throw $e;
            try {
                await $this->query->withSavepointIfNeeded(
                    () ==> $this->attachModel($existing, $joining),
                );
                return $existing;
            } catch (
                \Illuminate\Database\UniqueConstraintViolationException $_
            ) {
                $attached = await self::rows<TInsert, TUpdate>(
                    $this->query->clone()->useWritePdo(),
                )
                    ->firstOrNew($attributes);
                if (!self::modelExists($attached)) throw $e;
                return $attached;
            }
        }
    }

    // Update the attached model with the attributes; else update the
    // related model with them, or create it, and attach it.
    <<__Override>>
    public async function updateOrCreate<TInsert, TUpdate>(
        TInsert $attributes,
        TUpdate $values,
        dict<string, \HackCompat\Scalar> $joining = dict[],
    ): Awaitable<TModel>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        $attached = await self::rows<TInsert, TUpdate>($this->query->clone())
            ->firstOrNew($attributes);
        if (self::modelExists($attached))
            return await self::rows<TInsert, TUpdate>($this->query->clone())
                ->updateOrCreate($attributes, $values);
        $instance = await self::rows<TInsert, TUpdate>($this->newRelatedQuery())
            ->updateOrCreate($attributes, $values);
        await $this->attachModel($instance, $joining);
        return $instance;
    }

    public async function getResults(): Awaitable<vec<TModel>> {
        if ($this->getParentKey() is null) return vec[];
        return await $this->get();
    }

    // The parent's key value, or null for an unsaved parent.
    public function getParentKey(): ?arraykey {
        return ($this->parentKeyValue)();
    }

    // The pivot table.
    public function getTable(): string {
        return $this->table;
    }

    public function getRelationName(): ?string {
        return $this->relationName;
    }

    // The pivot column holding the parent's key.
    public function getForeignPivotKeyName(): string {
        return $this->foreignPivotKey;
    }

    // The pivot column holding the related model's key.
    public function getRelatedPivotKeyName(): string {
        return $this->relatedPivotKey;
    }

    public function getParentKeyName(): string {
        return $this->parentKey;
    }

    public function getQualifiedForeignPivotKeyName(): string {
        return $this->table.'.'.$this->foreignPivotKey;
    }

    public function getQualifiedRelatedPivotKeyName(): string {
        return $this->table.'.'.$this->relatedPivotKey;
    }

    <<__Override>>
    public function getQualifiedParentKeyName(): string {
        return $this->parentTable().'.'.$this->parentKey;
    }

    public function getExistenceCompareKey(): string {
        return $this->getQualifiedForeignPivotKeyName();
    }

    // The related model's key, which the pivot's related column points at.
    public function getRelatedKeyName(): string {
        return $this->relatedKey->name();
    }

    public function getQualifiedRelatedKeyName(): string {
        return $this->relatedTable().'.'.$this->relatedKey->name();
    }

    // The name related models would carry their pivot under.
    public function getPivotAccessor(): string {
        return $this->accessor;
    }

    public function as(string $accessor): this {
        $this->accessor = $accessor;
        return $this;
    }

    // The pivot model's class.
    // Laravel's using: the pivot model the relation builds for its pivot
    // rows. Laravel names a class to instantiate; here the factory builds
    // the relation's typed pivot from the row and whether it exists.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    // Laravel's using(): the pivot model the relation writes through.
    // Every relation here builds its generated pivot model; using() also
    // makes attach, detach and updateExistingPivot save and delete pivot
    // models, firing their events, as Laravel does for a custom pivot class.
    public function using(
        (function(\HackCompat\RawRow, bool): TPivot) $factory,
    ): this {
        $this->pivotFactory = $factory;
        $this->usesCustomPivot = true;
        return $this;
    }

    <<__Override>>
    protected function usesCustomPivotClass(): bool {
        return $this->usesCustomPivot;
    }

    public function getPivotClass(): string {
        $pivot = $this->newPivot();
        invariant($pivot is Pivot<_, _, _, _, _>, 'Expected a pivot model');
        return \get_class($pivot);
    }

    public function qualifyPivotColumn(string $column): string {
        return Str\contains($column, '.') ? $column : $this->table.'.'.$column;
    }

    // Filters on a pivot column and writes its value on attach.
    public function withPivotValue(
        string $column,
        \HackCompat\Scalar $value,
    ): this {
        $this->pivotValues[$column] = $value;
        return $this->wherePivot($column, Comparison::EQ, $value);
    }

    // Writes timestamps on attached and updated pivot rows. Without names
    // the columns are the parent's timestamp columns.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function withTimestamps(
        ?\HackCompat\Database\PivotTimestampColumn $createdAt = null,
        ?\HackCompat\Database\PivotTimestampColumn $updatedAt = null,
    ): this {
        $created = $createdAt === false
            ? null
            : (
                $createdAt is string
                    ? $createdAt
                    : parent::createdAt() ?? 'created_at'
            );
        $updated = $updatedAt === false
            ? null
            : (
                $updatedAt is string
                    ? $updatedAt
                    : parent::updatedAt() ?? 'updated_at'
            );
        if ($created is null && $updated is null) return $this;
        $this->pivotTimestampColumns = tuple($created, $updated);
        return $this->withPivot(...Vec\filter_nulls(vec[$created, $updated]));
    }

    // The pivot's creation timestamp column.
    <<__Override>>
    public function createdAt(): ?string {
        return $this->pivotTimestampColumns[0] ?? parent::createdAt();
    }

    <<__Override>>
    public function updatedAt(): ?string {
        return $this->pivotTimestampColumns[1] ?? parent::updatedAt();
    }

    /**
     * Orders by a pivot column. Without a join, the order reads the
     * parent's pivot row for each related model through a correlated
     * subquery.
     */
    public function orderByPivot(
        string $column,
        Direction $direction = Direction::ASC,
    ): this {
        $this->query->orderByRaw(
            Sql::raw('(SELECT ')
                ->then(Sql::column($this->table, $column))
                ->then(Sql::raw(' FROM '))
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE '))
                ->then($this->valueScope())
                ->then(Sql::raw(' AND '))
                ->then(Sql::column($this->table, $this->relatedPivotKey))
                ->then(Sql::raw(' = '))
                ->then(
                    Sql::column(
                        $this->relatedTable(),
                        $this->relatedKey->name(),
                    ),
                )
                ->then(
                    $direction === Direction::DESC
                        ? Sql::raw(' LIMIT 1) DESC')
                        : Sql::raw(' LIMIT 1) ASC'),
                ),
        );
        return $this;
    }

    public function orderByPivotDesc(string $column): this {
        return $this->orderByPivot($column, Direction::DESC);
    }

    // The related ids attached to the parent, read from the pivot table.
    public async function allRelatedIds(): Awaitable<vec<T>> {
        $rows = (
            await $this->query->getConnection()->execute(
                Sql::raw('SELECT ')
                    ->then(Sql::identifier($this->relatedPivotKey))
                    ->then(Sql::raw(' FROM '))
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then($this->pivotScope()),
            )
        )['rows'];
        return Vec\map(
            $rows,
            $row ==>
                $this->decodeRelatedKey($row[$this->relatedPivotKey] ?? null),
        );
    }

    /**
     * Saves the related model and attaches it. Laravel's create() and
     * createMany() take untyped attributes; build the model with the
     * related query's make() and pass it here instead.
     */
    public async function save(
        \Illuminate\Database\Connection $db,
        TModel $model,
        dict<string, \HackCompat\Scalar> $pivotAttributes = dict[],
    ): Awaitable<TModel> {
        invariant(
            $model is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        await $model->save();
        $key = $this->decodeRelatedKey(
            $model->getAttributes()[$this->relatedKey->name()] ?? null,
        );
        await $this->attach($db, keyset[$key], $pivotAttributes);
        return $model;
    }

    public async function saveMany(
        \Illuminate\Database\Connection $db,
        vec<TModel> $models,
        dict<string, \HackCompat\Scalar> $pivotAttributes = dict[],
    ): Awaitable<vec<TModel>> {
        foreach ($models as $model) {
            await $this->save($db, $model, $pivotAttributes);
        }
        return $models;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function saveQuietly(
        \Illuminate\Database\Connection $db,
        TModel $model,
        dict<string, \HackCompat\Scalar> $pivotAttributes = dict[],
    ): Awaitable<TModel> {
        return \Hacklar\ModelEventContext::without(
            () ==> $this->save($db, $model, $pivotAttributes),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function saveManyQuietly(
        \Illuminate\Database\Connection $db,
        vec<TModel> $models,
        dict<string, \HackCompat\Scalar> $pivotAttributes = dict[],
    ): Awaitable<vec<TModel>> {
        return \Hacklar\ModelEventContext::without(
            () ==> $this->saveMany($db, $models, $pivotAttributes),
        );
    }

    protected function parentTable(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getTable();
    }

    protected function relatedTable(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable();
    }

    protected function pivotOwner(): arraykey {
        $owner = $this->getParentKey();
        invariant($owner is nonnull, 'A pivot write needs a parent key');
        return $owner;
    }

    protected function decodeRelatedKey(mixed $value): T {
        return $this->relatedKey->read(dict[
            $this->relatedKey->name() => \Hacklar\Value::scalar($value),
        ]);
    }

    // The parent's pivot rows, before withPivotValue() filters; every
    // eager parent's rows while eager loading.
    protected function ownerScope(): Sql {
        $eager = $this->eagerParentKeys;
        if ($eager is nonnull)
            return self::inList($this->foreignPivotKey, $eager);
        return Sql::compare(
            $this->foreignPivotKey,
            Comparison::EQ,
            $this->getParentKey(),
        );
    }

    // The parent's pivot rows with the withPivotValue() columns.
    private function valueScope(): Sql {
        $clauses = vec[$this->ownerScope()];
        foreach ($this->pivotValues as $column => $value)
            $clauses[] = Sql::compare($column, Comparison::EQ, $value);
        return Sql::allOf($clauses);
    }

    /**
     * The pivot rows that writes and allRelatedIds() see: as in Laravel,
     * the wherePivot filters also narrow sync, detach and
     * updateExistingPivot. The filters keep SQL's AND/OR precedence.
     */
    protected function pivotScope(): Sql {
        $scope = $this->valueScope();
        if (C\is_empty($this->pivotWheres)) return $scope;
        $filters = null;
        foreach ($this->pivotWheres as list($condition, $or)) {
            $condition = $condition->parens();
            $filters = $filters is null
                ? $condition
                : $filters->then($or ? Sql::raw(' OR ') : Sql::raw(' AND '))
                    ->then($condition);
        }
        invariant($filters is nonnull, 'Expected a pivot filter');
        return Sql::allOf(vec[$scope, $filters->parens()]);
    }

    protected function basePivotRow(): dict<string, \HackCompat\Scalar> {
        return Dict\merge(
            $this->pivotValues,
            dict[$this->foreignPivotKey => $this->pivotOwner()],
        );
    }

    protected function pivotTimestamps(
        bool $creating,
    ): dict<string, \HackCompat\Scalar> {
        $columns = $this->pivotTimestampColumns;
        if ($columns is null) return dict[];
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        $now = $parent->freshTimestampString();
        list($createdAt, $updatedAt) = $columns;
        $timestamps = dict[];
        if ($creating && $createdAt is nonnull) $timestamps[$createdAt] = $now;
        if ($updatedAt is nonnull) $timestamps[$updatedAt] = $now;
        return $timestamps;
    }

    protected function newPivotInstance(
        \HackCompat\RawRow $attributes,
        bool $exists,
    ): TPivot {
        // As Laravel's newPivot(), the withPivotValue() values come first.
        $pivot = (
            $this->pivotFactory
        )(Dict\merge($this->pivotValues, $attributes), $exists);
        if ($pivot is Pivot<_, _, _, _, _>) {
            $pivot->setPivotKeys(
                $this->foreignPivotKey,
                $this->relatedPivotKey,
            );
            $pivot->setRelatedModel($this->getRelated());
        }
        $this->applyDeclaringChaperoneToPivot($pivot, $this->parent);
        return $pivot;
    }

    // The related key in the keys of the pivot rows matching the condition.
    private function relatedKeyIn(Sql $condition): Sql {
        return Sql::column($this->relatedTable(), $this->relatedKey->name())
            ->then(Sql::raw(' IN (SELECT '))
            ->then(Sql::identifier($this->relatedPivotKey))
            ->then(Sql::raw(' FROM '))
            ->then(Sql::identifier($this->table))
            ->then(Sql::raw(' WHERE '))
            ->then($condition)
            ->then(Sql::raw(')'));
    }

    private function addPivotWhere(Sql $condition, bool $or): this {
        $this->pivotWheres[] = tuple($condition, $or);
        $sql = $this->relatedKeyIn(
            Sql::allOf(vec[$this->valueScope(), $condition->parens()]),
        );
        if ($or) $this->query->orWhereRaw($sql);
        else $this->query->whereRaw($sql);
        return $this;
    }

    public function wherePivot(
        string $column,
        Comparison $operator,
        \HackCompat\Scalar $value,
    ): this {
        return $this->addPivotWhere(
            Sql::compare($column, $operator, $value),
            false,
        );
    }

    public function orWherePivot(
        string $column,
        Comparison $operator,
        \HackCompat\Scalar $value,
    ): this {
        return $this->addPivotWhere(
            Sql::compare($column, $operator, $value),
            true,
        );
    }

    // Laravel's wherePivot(Closure): the callback narrows a query of the
    // pivot model, so the pivot's scopes apply, and its where clauses filter
    // the pivot rows. Hack has no union parameters, so the closure form has
    // its own name.
    public function wherePivotUsing<TPivotFields>(
        (function(
            TPivot,
        ): \Illuminate\Database\Query\Builder<TPivotFields>) $callback,
    ): this {
        return $this->pivotWhereUsing($callback, false);
    }

    public function orWherePivotUsing<TPivotFields>(
        (function(
            TPivot,
        ): \Illuminate\Database\Query\Builder<TPivotFields>) $callback,
    ): this {
        return $this->pivotWhereUsing($callback, true);
    }

    private function pivotWhereUsing<TPivotFields>(
        (function(
            TPivot,
        ): \Illuminate\Database\Query\Builder<TPivotFields>) $callback,
        bool $or,
    ): this {
        $condition = $callback($this->newPivot())->getWhereCondition();
        if ($condition is null) return $this;
        return $this->addPivotWhere($condition, $or);
    }

    // The IN test of a pivot column or of an expression over the pivot
    // table, which the pivot filter subquery reads from.
    private function pivotColumnIn(
        \HackCompat\Database\PivotColumn $column,
        vec<\HackCompat\Scalar> $values,
    ): Sql {
        if ($column is string) return Sql::inList($column, $values);
        $list = C\is_empty($values)
            ? Sql::raw('NULL')
            : Sql::join(Vec\map($values, Sql::value<>), Sql::raw(', '));
        return $column->getValue($this->query->getGrammar())
            ->parens()
            ->then(Sql::raw(' IN ('))
            ->then($list)
            ->then(Sql::raw(')'));
    }

    public function wherePivotIn(
        \HackCompat\Database\PivotColumn $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return
            $this->addPivotWhere($this->pivotColumnIn($column, $values), false);
    }

    public function orWherePivotIn(
        \HackCompat\Database\PivotColumn $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return
            $this->addPivotWhere($this->pivotColumnIn($column, $values), true);
    }

    public function wherePivotNotIn(
        \HackCompat\Database\PivotColumn $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(
            Sql::raw('NOT ')->then($this->pivotColumnIn($column, $values)),
            false,
        );
    }

    public function orWherePivotNotIn(
        \HackCompat\Database\PivotColumn $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(
            Sql::raw('NOT ')->then($this->pivotColumnIn($column, $values)),
            true,
        );
    }

    public function wherePivotNull(string $column): this {
        return $this->addPivotWhere(
            Sql::compare($column, Comparison::EQ, null),
            false,
        );
    }

    public function orWherePivotNull(string $column): this {
        return $this->addPivotWhere(
            Sql::compare($column, Comparison::EQ, null),
            true,
        );
    }

    public function wherePivotNotNull(string $column): this {
        return $this->addPivotWhere(
            Sql::compare($column, Comparison::NE, null),
            false,
        );
    }

    public function orWherePivotNotNull(string $column): this {
        return $this->addPivotWhere(
            Sql::compare($column, Comparison::NE, null),
            true,
        );
    }

    // Laravel's wherePivotBetween(): the two bounds are a (low, high) tuple.
    public function wherePivotBetween(
        string $column,
        (num, num) $values,
        string $boolean = 'and',
        bool $not = false,
    ): this {
        $between = Sql::between($column, $values[0], $values[1]);
        return $this->addPivotWhere(
            $not ? Sql::raw('NOT ')->then($between) : $between,
            $boolean === 'or',
        );
    }

    public function orWherePivotBetween(
        string $column,
        (num, num) $values,
    ): this {
        return $this->wherePivotBetween($column, $values, 'or');
    }

    public function wherePivotNotBetween(
        string $column,
        (num, num) $values,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $boolean = 'and',
    ): this {
        return $this->wherePivotBetween($column, $values, $boolean, true);
    }

    public function orWherePivotNotBetween(
        string $column,
        (num, num) $values,
    ): this {
        return $this->wherePivotBetween($column, $values, 'or', true);
    }
}
