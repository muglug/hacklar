namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, ModelEventContext, Sql};

/**
 * Laravel fills a new related model's foreign key with setAttribute by
 * name. Here the generated relation method supplies typed callbacks:
 * $newRelated builds a model from the relation's create shape (which omits
 * the foreign key), $associate points an existing model at the parent, and
 * $persist saves it.
 */
abstract class HasOneOrMany<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as ?arraykey,
    TCreate,
    TResult,
> extends Relation<TFields, TModel, TRelations, TParent, TQuery, TResult> {
    use Concerns\InteractsWithDictionary;
    use Concerns\SupportsInverseRelations<
        TFields,
        TModel,
        TRelations,
        TParent,
        TQuery,
        TResult,
    >;

    public function __construct(
        TQuery $query,
        TParent $parent,
        protected Column<TKey> $foreignKey,
        private string $localKey,
        private (function(): ?TKey) $parentKey,
        protected ?(function(TCreate): TModel) $newRelated,
        protected (function(TModel): void) $associate,
        protected (function(TModel): Awaitable<bool>) $persist,
        bool $constrain = true,
    ) {
        parent::__construct($query, $parent);
        if ($constrain) $this->addConstraints();
    }

    public function addConstraints(): void {
        if (!static::$constraints) return;
        // Qualified with the related table, as Laravel's foreign key is.
        $foreign =
            Sql::column($this->relatedTable(), $this->getForeignKeyName());
        $value = $this->getParentKey();
        $this->query
            ->whereRaw(
                $value is null
                    ? $foreign->then(Sql::raw(' IS NULL'))
                    : $foreign->then(Sql::raw(' = '))->then(Sql::value($value)),
            )
            ->whereRaw($foreign->then(Sql::raw(' IS NOT NULL')));
    }

    public function addEagerConstraints(vec<TParent> $models): void {
        $parent = $this->parent;
        $this->whereInEager(
            $this->whereInMethod($parent, $this->localKey),
            $this->getQualifiedForeignKeyName(),
            $this->getKeys($models, $this->localKey),
        );
    }

    // Set each model's single related model from the results.
    public function matchOne(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        return $this->matchOneOrMany($models, $results, $relation, 'one');
    }

    // Set each model's related models from the results.
    public function matchMany(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        return $this->matchOneOrMany($models, $results, $relation, 'many');
    }

    protected function matchOneOrMany(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
        string $type,
    ): vec<TParent> {
        $dictionary = $this->buildDictionary($results);
        foreach ($models as $model) {
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected a parent Eloquent model',
            );
            $value = $model->getAttributes()[$this->localKey] ?? null;
            if ($value is null) continue;
            $key = $this->getDictionaryKey($value);
            if (!C\contains_key($dictionary, $key)) continue;
            self::setRelationOn(
                $model,
                $relation,
                $this->getRelationValue($dictionary, $key, $type),
            );
            $matched = $dictionary[$key];
            if ($type === 'one') $matched = Vec\take($matched, 1);
            foreach ($matched as $item)
                $this->applyInverseRelationToModel($item, $model);
        }
        return $models;
    }

    // The first related model for "one", or all of them for "many".
    protected function getRelationValue(
        dict<arraykey, vec<TModel>> $dictionary,
        arraykey $key,
        string $type,
    ): mixed {
        $value = $dictionary[$key];
        return $type === 'one' ? C\first($value) : $value;
    }

    protected function oneOfManyCandidateConstraint(): ?Sql {
        return null;
    }

    // The related models grouped by the dictionary key of their foreign key.
    protected function buildDictionary(
        vec<TModel> $results,
    ): dict<arraykey, vec<TModel>> {
        $dictionary = dict[];
        $name = $this->getForeignKeyName();
        foreach ($results as $result) {
            invariant(
                $result is Model<_, _, _, _, _>,
                'Expected a related Eloquent model',
            );
            $value = $result->getAttributes()[$name] ?? null;
            if ($value is null) continue;
            $key = $this->getDictionaryKey($value);
            $dictionary[$key] ??= vec[];
            $dictionary[$key][] = $result;
        }
        return $dictionary;
    }

    public function getParentKey(): ?TKey {
        return ($this->parentKey)();
    }

    public function getForeignKeyName(): string {
        return $this->foreignKey->name();
    }

    public function getQualifiedForeignKeyName(): string {
        return $this->relatedTable().'.'.$this->getForeignKeyName();
    }

    public function getExistenceCompareKey(): string {
        return $this->getQualifiedForeignKeyName();
    }

    // A relation to the parent's own table reads it under an alias.
    <<__Override>>
    public function getRelationExistenceQuery<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        if ($parent->getTable() === $this->relatedTable())
            return $this->getRelationExistenceQueryForSelfRelation(
                $query,
                $parentQuery,
                $columns,
            );
        return
            parent::getRelationExistenceQuery($query, $parentQuery, $columns);
    }

    public function getRelationExistenceQueryForSelfRelation<TParentFields>(
        TQuery $query,
        \Illuminate\Database\Query\Builder<TParentFields> $parentQuery,
        ?Sql $columns = null,
    ): TQuery {
        if ($columns is nonnull) $query->selectRaw($columns);
        $hash = static::getRelationCountHash();
        return $query->from($hash)
            ->whereRaw(
                self::qualified($this->getQualifiedParentKeyName())
                    ->then(Sql::raw(' = '))
                    ->then(Sql::column($hash, $this->getForeignKeyName())),
            );
    }

    public function getLocalKeyName(): string {
        return $this->localKey;
    }

    public function getQualifiedParentKeyName(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getTable().'.'.$this->localKey;
    }

    protected function relatedTable(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable();
    }

    // A new related model points at the parent, as in Laravel's findOrNew().
    <<__Override>>
    protected function newRelatedModel(): TModel {
        $model = parent::newRelatedModel();
        if ($this->getParentKey() is nonnull) ($this->associate)($model);
        return $model;
    }

    // Points the model at the parent and gives it the withAttributes()
    // values of the relation's query that it has not set, as Laravel's does.
    protected function setForeignAttributesForCreate(TModel $model): void {
        $this->requireParentKey();
        ($this->associate)($model);
        $this->applyPendingAttributes($model);
    }

    private function applyPendingAttributes(TModel $model): TModel {
        $pending = $this->query->getPendingAttributes();
        if (C\is_empty($pending) || !$model is Model<_, _, _, _, _>)
            return $model;
        $model->setRawAttributes(Dict\merge($pending, $model->getAttributes()));
        return $model;
    }

    private function requireParentKey(): void {
        invariant(
            $this->getParentKey() is nonnull,
            'A relation write needs a parent key',
        );
    }

    public function make(TCreate $attributes): TModel {
        $this->requireParentKey();
        $new = $this->newRelated;
        if ($new is null)
            throw new \LogicException(
                'This relation does not support creating models',
            );
        return $this->applyInverseRelationToModel(
            $this->applyPendingAttributes($new($attributes)),
        );
    }

    public function makeMany(vec<TCreate> $records): vec<TModel> {
        return Vec\map($records, $attributes ==> $this->make($attributes));
    }

    public async function save(TModel $model): Awaitable<?TModel> {
        $this->setForeignAttributesForCreate($model);
        $this->applyInverseRelationToModel($model);
        return await ($this->persist)($model) ? $model : null;
    }

    public async function saveMany(
        vec<TModel> $models,
    ): Awaitable<vec<TModel>> {
        foreach ($models as $model) {
            await $this->save($model);
        }
        return $models;
    }

    public async function create(TCreate $attributes): Awaitable<TModel> {
        $model = $this->make($attributes);
        await ($this->persist)($model);
        return $model;
    }

    public async function createMany(
        vec<TCreate> $records,
    ): Awaitable<vec<TModel>> {
        $models = vec[];
        foreach ($records as $attributes) {
            $models[] = await $this->create($attributes);
        }
        return $models;
    }

    public function saveQuietly(TModel $model): Awaitable<?TModel> {
        return ModelEventContext::without(() ==> $this->save($model));
    }

    public function saveManyQuietly(
        vec<TModel> $models,
    ): Awaitable<vec<TModel>> {
        return ModelEventContext::without(() ==> $this->saveMany($models));
    }

    public function createQuietly(TCreate $attributes): Awaitable<TModel> {
        return ModelEventContext::without(() ==> $this->create($attributes));
    }

    public function createManyQuietly(
        vec<TCreate> $records,
    ): Awaitable<vec<TModel>> {
        return ModelEventContext::without(() ==> $this->createMany($records));
    }

    /**
     * Create shapes are typed, so there is no mass-assignment guard to
     * bypass: the force variants create exactly like create().
     */
    public function forceCreate(TCreate $attributes): Awaitable<TModel> {
        return $this->create($attributes);
    }

    public function forceCreateQuietly(TCreate $attributes): Awaitable<TModel> {
        return $this->createQuietly($attributes);
    }

    public function forceCreateMany(
        vec<TCreate> $records,
    ): Awaitable<vec<TModel>> {
        return $this->createMany($records);
    }

    public function forceCreateManyQuietly(
        vec<TCreate> $records,
    ): Awaitable<vec<TModel>> {
        return $this->createManyQuietly($records);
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
