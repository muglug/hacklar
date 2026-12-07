namespace Illuminate\Database\Eloquent\Relations\Concerns;

use type HH\EnumClass\Label;
use type Illuminate\Database\Eloquent\{Builder, OneOfManyAggregate};
use type Illuminate\Database\Eloquent\Relations\HasOneOrMany;
use type Hacklar\{Column, Direction};
use type HackCompat\{Scalar};

trait CanBeOneOfMany<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TCreate,
> {
    require extends HasOneOrMany<
        TFields,
        TModel,
        TParent,
        TQuery,
        TKey,
        TCreate,
        ?TModel,
    >;

    public function ofMany<TValue as Scalar>(
        Label<TFields, Column<TValue>> $column,
        Direction $direction = Direction::DESC,
    ): this {
        return $this->rankOfMany($column, $direction);
    }

    public function ofManyColumns(
        vec<OneOfManyAggregate<TFields>> $columns,
        ?(function(TQuery): mixed) $candidates = null,
    ): this {
        $this->query->whereOneOfManyColumns(
            $this->foreignKey,
            $this->parentKeys(),
            $columns,
            $this->oneOfManyCandidateConstraint(),
            $candidates,
        );
        return $this;
    }

    public function latestOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column = null,
    ): this {
        return $this->rankOfMany($column, Direction::DESC);
    }

    public function oldestOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column = null,
    ): this {
        return $this->rankOfMany($column, Direction::ASC, Direction::DESC);
    }

    private function rankOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column,
        Direction $direction,
        ?Direction $tieDirection = null,
    ): this {
        $this->query->whereOneOfMany(
            $this->foreignKey,
            $column,
            $direction,
            $this->parentKeys(),
            $tieDirection,
            $this->oneOfManyCandidateConstraint(),
        );
        return $this;
    }

    private function parentKeys(): vec<TKey> {
        $key = $this->getParentKey();
        return $key is null ? vec[] : vec[$key];
    }
}
