namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\Vec;
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, Sql};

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
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TCreate,
    TResult,
> extends Relation<TFields, TModel, TParent, TQuery, TResult> {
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
        $foreign = $this->getForeignKeyName();
        $this->query
            ->whereRaw(
                Sql::compare($foreign, Comparison::EQ, $this->getParentKey()),
            )
            ->whereRaw(Sql::compare($foreign, Comparison::NE, null));
    }

    protected function oneOfManyCandidateConstraint(): ?Sql {
        return null;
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

    public function getLocalKeyName(): string {
        return $this->localKey;
    }

    public function getQualifiedParentKeyName(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getTable().'.'.$this->localKey;
    }

    protected function relatedTable(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable();
    }

    protected function setForeignAttributesForCreate(TModel $model): void {
        $this->requireParentKey();
        ($this->associate)($model);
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
        return $new($attributes);
    }

    public function makeMany(vec<TCreate> $records): vec<TModel> {
        return Vec\map($records, $attributes ==> $this->make($attributes));
    }

    public async function save(TModel $model): Awaitable<?TModel> {
        $this->setForeignAttributesForCreate($model);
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
}
