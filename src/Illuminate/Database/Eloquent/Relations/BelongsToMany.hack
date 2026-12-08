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
 * pivot table, built by a factory from bin/models, so using() is not
 * ported: Laravel instantiates the class it names. Pivot writes take the
 * connection and run in a transaction that locks the parent row.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] MorphToMany extends this relation. */
class BelongsToMany<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    T as arraykey,
    TPivot,
> extends Relation<TFields, TModel, TParent, TQuery, vec<TModel>> {
    use Concerns\InteractsWithPivotTable<T, TPivot>;
    use Concerns\SupportsPivotInverseRelations<TParent, TModel, TPivot>;

    private string $accessor = 'pivot';
    private dict<string, \HackCompat\Scalar> $pivotValues = dict[];
    // Pivot filters with whether each joins the previous ones with OR.
    private vec<(Sql, bool)> $pivotWheres = vec[];
    private ?(string, string) $pivotTimestampColumns = null;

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
        $this->query->whereRaw($this->relatedKeyIn($this->ownerScope()));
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
    public function getPivotClass(): string {
        $pivot = $this->newPivot();
        invariant($pivot is Pivot<_, _, _, _>, 'Expected a pivot model');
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
        ?string $createdAt = null,
        ?string $updatedAt = null,
    ): this {
        $this->pivotTimestampColumns = tuple(
            $createdAt ?? parent::createdAt() ?? 'created_at',
            $updatedAt ?? parent::updatedAt() ?? 'updated_at',
        );
        return $this->withPivot(
            $this->pivotTimestampColumns[0],
            $this->pivotTimestampColumns[1],
        );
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
            $model is Model<_, _, _, _>,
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
            $parent is Model<_, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getTable();
    }

    protected function relatedTable(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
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

    // The parent's pivot rows, before withPivotValue() filters.
    protected function ownerScope(): Sql {
        return Sql::compare(
            $this->foreignPivotKey,
            Comparison::EQ,
            $this->getParentKey(),
        );
    }

    // The parent's pivot rows with the withPivotValue() columns.
    protected function valueScope(): Sql {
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
            $parent is Model<_, _, _, _>,
            'Expected a parent Eloquent model',
        );
        $now = $parent->freshTimestampString();
        list($createdAt, $updatedAt) = $columns;
        return $creating
            ? dict[$createdAt => $now, $updatedAt => $now]
            : dict[$updatedAt => $now];
    }

    protected function newPivotInstance(
        \HackCompat\RawRow $attributes,
        bool $exists,
    ): TPivot {
        $pivot = ($this->pivotFactory)($attributes, $exists);
        if ($pivot is Pivot<_, _, _, _>) {
            $pivot->setPivotKeys(
                $this->foreignPivotKey,
                $this->relatedPivotKey,
            );
            $pivot->setRelatedModel($this->getRelated());
        }
        $this->applyChaperonesToPivot($pivot, $this->parent);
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

    public function wherePivotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(Sql::inList($column, $values), false);
    }

    public function orWherePivotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(Sql::inList($column, $values), true);
    }

    public function wherePivotNotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(
            Sql::raw('NOT ')->then(Sql::inList($column, $values)),
            false,
        );
    }

    public function orWherePivotNotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(
            Sql::raw('NOT ')->then(Sql::inList($column, $values)),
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

    public function wherePivotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(Sql::between($column, $low, $high), false);
    }

    public function orWherePivotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(Sql::between($column, $low, $high), true);
    }

    public function wherePivotNotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(
            Sql::raw('NOT ')->then(Sql::between($column, $low, $high)),
            false,
        );
    }

    public function orWherePivotNotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(
            Sql::raw('NOT ')->then(Sql::between($column, $low, $high)),
            true,
        );
    }
}
