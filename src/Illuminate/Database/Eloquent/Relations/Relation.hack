namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Database\Eloquent\{Builder, Model, ModelNotFoundException};
use type Hacklar\Sql;

abstract class Relation<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TResult,
> {
    use \HackCompat\Database\ForwardsRelationQueries<
        TFields,
        TModel,
        TRelations,
        TQuery,
    >;
    use \Illuminate\Support\Traits\Conditionable;

    public function __construct(
        protected TQuery $query,
        protected TParent $parent,
    ) {}

    /**
     * Laravel's constructors call addConstraints(), which skips the
     * single-parent constraint while noConstraints() runs, as eager loading
     * does before addEagerConstraints(). The callbacks run synchronously:
     * build the relation inside the callback and await its queries after.
     */
    protected static bool $constraints = true;
    protected static bool $constraintsForNestedRelations = false;
    private bool $eagerKeysWereEmpty = false;

    public static function noConstraints<T>((function(): T) $callback): T {
        return static::withoutConstraints($callback, false);
    }

    public static function noConstraintsForRelation<T>(
        (function(): T) $callback,
    ): T {
        return static::withoutConstraints($callback, true);
    }

    protected static function withoutConstraints<T>(
        (function(): T) $callback,
        bool $constraintsForNestedRelations,
    ): T {
        $previous = static::$constraints;
        $previousNested = static::$constraintsForNestedRelations;
        static::$constraints = false;
        static::$constraintsForNestedRelations = $constraintsForNestedRelations;
        try {
            return $callback();
        } finally {
            static::$constraints = $previous;
            static::$constraintsForNestedRelations = $previousNested;
        }
    }

    public static function withConstraints<T>((function(): T) $callback): T {
        $previous = static::$constraints;
        static::$constraints = true;
        try {
            return $callback();
        } finally {
            static::$constraints = $previous;
        }
    }

    public static function withConstraintsForNestedRelation<T>(
        (function(): T) $callback,
    ): T {
        return static::$constraintsForNestedRelations
            ? static::withConstraints($callback)
            : $callback();
    }

    // The single-parent constraint; implementations skip it while
    // noConstraints() runs.
    abstract public function addConstraints(): void;

    // Constrain the query to the related rows of all the models.
    abstract public function addEagerConstraints(vec<TParent> $models): void;

    /**
     * Set the relation's empty value on each model, and set the matching
     * results on each model. Laravel names the relation; here the name is
     * resolved to the parent model's generated relation label, see
     * HasRelationships::setRelationNamed().
     */
    abstract public function initRelation(
        vec<TParent> $models,
        string $relation,
    ): vec<TParent>;

    abstract public function match(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent>;

    abstract public function getResults(): Awaitable<TResult>;

    // Set a relation on a parent by name, as Laravel's setRelation does.
    protected static function setRelationOn(
        mixed $model,
        string $relation,
        mixed $value,
    ): void {
        invariant($model is Model<_, _, _, _, _>, 'Expected an Eloquent model');
        $model->setRelationNamed($relation, $value);
    }

    // The unique key values of the models, sorted, as Laravel's getKeys().
    protected function getKeys(
        vec<TParent> $models,
        ?string $key = null,
    ): vec<arraykey> {
        $keys = keyset[];
        foreach ($models as $model) {
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected an Eloquent model',
            );
            $value = $key is null
                ? $model->getKey()
                : $model->getAttributes()[$key] ?? null;
            if ($value is arraykey) $keys[] = $value;
        }
        return Vec\sort(vec($keys));
    }

    /**
     * Laravel calls the named builder method. The names it passes,
     * whereIn and whereIntegerInRaw, both become a bound IN list here;
     * whereNotIn and whereIntegerNotInRaw negate it.
     */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    protected function whereInEager(
        string $whereIn,
        string $key,
        vec<arraykey> $modelKeys,
        ?TQuery $query = null,
    ): void {
        $list = self::inList($key, $modelKeys);
        if ($whereIn === 'whereNotIn' || $whereIn === 'whereIntegerNotInRaw')
            $list = Sql::raw('NOT ')->then($list->parens());
        ($query ?? $this->query)->whereRaw($list);
        if (C\is_empty($modelKeys)) $this->eagerKeysWereEmpty = true;
    }

    protected function whereInMethod(mixed $model, string $key): string {
        invariant($model is Model<_, _, _, _, _>, 'Expected an Eloquent model');
        $segments = Str\split($key, '.');
        return $model->getKeyName() === C\lastx($segments) &&
            C\contains(vec['int', 'integer'], $model->getKeyType())
            ? 'whereIntegerInRaw'
            : 'whereIn';
    }

    // A possibly table-qualified column IN the values.
    protected static function inList(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): Sql {
        $parts = Str\split($column, '.');
        $field = C\count($parts) === 2
            ? Sql::column($parts[0], $parts[1])
            : Sql::identifier($column);
        if (C\is_empty($values)) return $field->then(Sql::raw(' IN (NULL)'));
        return $field->then(Sql::raw(' IN ('))
            ->then(
                Sql::join(
                    Vec\map($values, $v ==> Sql::value($v)),
                    Sql::raw(', '),
                ),
            )
            ->then(Sql::raw(')'));
    }

    public function get(): Awaitable<vec<TModel>> {
        return $this->query->get();
    }

    public function first(): Awaitable<?TModel> {
        return $this->query->first();
    }

    public function firstOrFail(): Awaitable<TModel> {
        return $this->query->firstOrFail();
    }

    public function sole(): Awaitable<TModel> {
        return $this->query->sole();
    }

    /**
     * Laravel forwards find() through __call to the generated query's typed
     * lookup. The relation's query is generic here, so these look models up
     * by a single primary key value on a copy of the relation's query.
     */
    public function find(arraykey $id): Awaitable<?TModel> {
        return $this->query->clone()->whereKey($id)->first();
    }

    public function findMany(vec<arraykey> $ids): Awaitable<vec<TModel>> {
        $query = $this->query->clone();
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $query->whereRaw(Sql::inList($related->getKeyName(), $ids))
            ->get();
    }

    public async function findOrFail(arraykey $id): Awaitable<TModel> {
        $model = await $this->find($id);
        if ($model is nonnull) return $model;
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        throw
            (new ModelNotFoundException())->setModel(\get_class($related), $id);
    }

    public async function findOr(
        arraykey $id,
        (function(): Awaitable<TModel>) $callback,
    ): Awaitable<TModel> {
        $model = await $this->find($id);
        if ($model is nonnull) return $model;
        return await $callback();
    }

    // The model with the key, or a new related model.
    public async function findOrNew(arraykey $id): Awaitable<TModel> {
        return await $this->find($id) ?? $this->newRelatedModel();
    }

    protected function newRelatedModel(): TModel {
        return $this->query->newModelInstance();
    }

    public function getQuery(): TQuery {
        return $this->query;
    }

    public function getParent(): TParent {
        return $this->parent;
    }

    public function getRelated(): TModel {
        return $this->query->getModel();
    }

    public function getModel(): TModel {
        return $this->query->getModel();
    }

    public function getRelatedClass(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return \get_class($related);
    }

    // The parent's qualified primary key.
    public function getQualifiedParentKeyName(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getQualifiedKeyName();
    }

    // The parent model's timestamp columns, as Laravel's createdAt() and
    // updatedAt() return.
    public function createdAt(): ?string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getCreatedAtColumn();
    }

    public function updatedAt(): ?string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getUpdatedAtColumn();
    }

    public function relatedUpdatedAt(): ?string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getUpdatedAtColumn();
    }

    // The relation's query; Eloquent builders extend the base query builder
    // here, so the base query is the same object.
    public function getBaseQuery(): TQuery {
        return $this->query;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getRelationQuery(): TQuery {
        return $this->query;
    }

    // A copy with the global scopes applied, which later changes to the
    // relation's query do not affect.
    public function toBase(): TQuery {
        return $this->query->applyScopes()->clone();
    }

    // Touch the related models' updated_at column through the relation's
    // query unless the related model ignores touches.
    public async function touch(): Awaitable<void> {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        if (!$related::isIgnoringTouch(\get_class($related)))
            await $this->query->touch();
    }

    public async function getEager(): Awaitable<vec<TModel>> {
        if ($this->eagerKeysWereEmpty) return vec[];
        return await $this->get();
    }

    // A new, unsaved related model.
    public function newModelInstance(): TModel {
        return $this->query->newModelInstance();
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setQuery(TQuery $query): this {
        $this->query = $query;
        return $this;
    }

    /**
     * Laravel's rawUpdate runs the update without global scopes; the
     * update is the related query's typed row.
     */
    public function rawUpdate<TInsert, TUpdate>(
        TUpdate $attributes,
    ): Awaitable<int>
    where
        TQuery as \HackCompat\Database\RowWrites<
            TFields,
            TModel,
            TRelations,
            TInsert,
            TUpdate,
        > {
        $query = $this->query->clone()->withoutGlobalScopes();
        return self::rowsOf<TInsert, TUpdate>($query)->update($attributes);
    }

    private static function rowsOf<TInsert, TUpdate>(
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

    /**
     * Constrain a related query to the rows of the parent query's rows,
     * as a correlated existence subquery. Laravel compares the columns with
     * whereColumn; the comparison here is written from the qualified names.
     * Laravel's columns argument becomes an optional select expression.
     */
    public function getRelationExistenceQuery<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        if ($columns is nonnull) $query->selectRaw($columns);
        return $query->whereRaw(
            self::qualified($this->getQualifiedParentKeyName())
                ->then(Sql::raw(' = '))
                ->then(self::qualified($this->getExistenceCompareKey())),
        );
    }

    public function getRelationExistenceCountQuery<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
    ): TQuery {
        return $this->getRelationExistenceQuery(
            $query,
            $parentQuery,
            Sql::raw('count(*)'),
        );
    }

    // The key of the related rows that the parent key is compared with.
    abstract public function getExistenceCompareKey(): string;

    // A possibly table-qualified column name.
    protected static function qualified(string $column): Sql {
        $parts = Str\split($column, '.');
        return C\count($parts) === 2
            ? Sql::column($parts[0], $parts[1])
            : Sql::identifier($column);
    }

    private static int $selfJoinCount = 0;

    // A unique alias for self-relation existence subqueries.
    public function getRelationCountHash(
        bool $incrementJoinCount = true,
    ): string {
        if ($incrementJoinCount) self::$selfJoinCount++;
        return 'laravel_reserved_'.self::$selfJoinCount;
    }

    private static dict<string, classname<nonnull>> $morphMap = dict[];
    private static bool $requireMorphMap = false;

    // Aliases stored in morph type columns, mapped to model classes.
    // Laravel keys the map by alias, as here.
    public static function morphMap(
        ?dict<string, classname<nonnull>> $map = null,
        bool $merge = true,
    ): dict<string, classname<nonnull>> {
        if ($map is nonnull)
            self::$morphMap = $merge ? Dict\merge(self::$morphMap, $map) : $map;
        return self::$morphMap;
    }

    public static function enforceMorphMap(
        dict<string, classname<nonnull>> $map,
        bool $merge = true,
    ): dict<string, classname<nonnull>> {
        self::requireMorphMap();
        return self::morphMap($map, $merge);
    }

    public static function requireMorphMap(bool $requireMorphMap = true): void {
        self::$requireMorphMap = $requireMorphMap;
    }

    public static function requiresMorphMap(): bool {
        return self::$requireMorphMap;
    }

    /**
     * Laravel keys a list of model classes by their tables, and returns an
     * alias map as it is. Hack cannot instantiate a model class without an
     * executor, so each class builds a new instance on the given executor,
     * or on the default resolved connection, to read its table.
     */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function buildMorphMapFromModels(
        ?vec<class<\HackCompat\Database\EloquentModel>> $models = null,
        ?\Hacklar\Executor $db = null,
    ): ?dict<string, class<\HackCompat\Database\EloquentModel>> {
        if ($models is null) return null;
        $db ??= Model::resolveConnection();
        $map = dict[];
        foreach ($models as $model)
            $map[$model::newModelOn($db)->getTable()] = $model;
        return $map;
    }

    public static function getMorphedModel(string $alias): ?classname<nonnull> {
        return self::$morphMap[$alias] ?? null;
    }

    // The alias for a class, or the class name when it has none.
    public static function getMorphAlias(
        classname<nonnull> $className,
    ): string {
        foreach (self::$morphMap as $alias => $class) {
            if ($class === $className) return $alias;
        }
        if (self::$requireMorphMap)
            throw new \Illuminate\Database\ClassMorphViolationException(
                $className,
            );
        return $className;
    }

    public function __clone(): void {
        $this->query = clone $this->query;
    }
}
