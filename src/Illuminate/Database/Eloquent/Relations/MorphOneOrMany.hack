namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, Sql};

abstract class MorphOneOrMany<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TCreate,
    TResult,
> extends HasOneOrMany<TFields, TModel, TParent, TQuery, TKey, TResult> {
    public function __construct(
        TQuery $query,
        TParent $parent,
        Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        protected string $morphType,
        protected string $morphClass,
        protected ?(function(TCreate): TModel) $newRelated,
        protected (function(TModel): void) $associate,
        protected (function(TModel): Awaitable<bool>) $persist,
        bool $constrain = true,
    ) {
        parent::__construct(
            $query,
            $parent,
            $foreignKey,
            $localKey,
            $parentKey,
            $constrain,
        );
    }

    <<__Override>>
    public function addConstraints(): void {
        $this->query->whereRaw($this->morphTypePredicate());
        parent::addConstraints();
    }

    protected function morphTypePredicate(): Sql {
        return
            Sql::compare($this->morphType, Comparison::EQ, $this->morphClass);
    }

    public function getQualifiedMorphType(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable().'.'.$this->getMorphType();
    }

    public function getMorphType(): string {
        return $this->morphType;
    }

    public function getMorphClass(): string {
        return $this->morphClass;
    }

    protected function setForeignAttributesForCreate(TModel $model): void {
        invariant(
            $this->getParentKey() is nonnull,
            'A polymorphic relation write needs a parent key',
        );
        ($this->associate)($model);
    }

    public function make(TCreate $attributes): TModel {
        invariant(
            $this->getParentKey() is nonnull,
            'A polymorphic relation write needs a parent key',
        );
        $new = $this->newRelated;
        if ($new is null)
            throw new \LogicException(
                'This polymorphic relation does not support creating models',
            );
        return $new($attributes);
    }

    public async function save(TModel $model): Awaitable<?TModel> {
        $this->setForeignAttributesForCreate($model);
        return await ($this->persist)($model) ? $model : null;
    }

    public async function create(TCreate $attributes): Awaitable<TModel> {
        $model = $this->make($attributes);
        await ($this->persist)($model);
        return $model;
    }
}
