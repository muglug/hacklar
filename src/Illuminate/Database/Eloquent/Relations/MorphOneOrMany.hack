namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;
use type Hacklar\{Column, Comparison, Sql};

abstract class MorphOneOrMany<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as ?arraykey,
    TCreate,
    TResult,
>
    extends HasOneOrMany<
        TFields,
        TModel,
        TRelations,
        TParent,
        TQuery,
        TKey,
        TCreate,
        TResult,
    > {
    public function __construct(
        TQuery $query,
        TParent $parent,
        Column<TKey> $foreignKey,
        string $localKey,
        (function(): ?TKey) $parentKey,
        protected string $morphType,
        protected string $morphClass,
        ?(function(TCreate): TModel) $newRelated,
        (function(TModel): void) $associate,
        (function(TModel): Awaitable<bool>) $persist,
        bool $constrain = true,
    ) {
        parent::__construct(
            $query,
            $parent,
            $foreignKey,
            $localKey,
            $parentKey,
            $newRelated,
            $associate,
            $persist,
            $constrain,
        );
    }

    <<__Override>>
    public function addConstraints(): void {
        if (!static::$constraints) return;
        $this->query->whereRaw($this->morphTypePredicate());
        parent::addConstraints();
    }

    <<__Override>>
    public function addEagerConstraints(vec<TParent> $models): void {
        parent::addEagerConstraints($models);
        $this->query->whereRaw($this->morphTypePredicate());
    }

    protected function morphTypePredicate(): Sql {
        return
            Sql::compare($this->morphType, Comparison::EQ, $this->morphClass);
    }

    public function getQualifiedMorphType(): string {
        return $this->relatedTable().'.'.$this->getMorphType();
    }

    public function getMorphType(): string {
        return $this->morphType;
    }

    public function getMorphClass(): string {
        return $this->morphClass;
    }
}
