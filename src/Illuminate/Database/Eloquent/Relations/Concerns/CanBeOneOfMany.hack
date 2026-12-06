namespace Illuminate\Database\Eloquent\Relations\Concerns;

use type HH\EnumClass\Label;
use type Illuminate\Database\Eloquent\Builder;
use type Illuminate\Database\Eloquent\Relations\HasOneOrMany;
use type Lara\{Column, Direction, Scalar};

trait CanBeOneOfMany<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
> {
    require extends HasOneOrMany<
        TFields,
        TModel,
        TParent,
        TQuery,
        TKey,
        ?TModel,
    >;

    public function ofMany<TValue as Scalar>(
        Label<TFields, Column<TValue>> $column,
        Direction $direction = Direction::DESC,
    ): this {
        return $this->rankOfMany($column, $direction);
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
        $key = $this->getParentKey();
        $this->query->whereOneOfMany(
            $this->foreignKey,
            $column,
            $direction,
            $key is null ? vec[] : vec[$key],
            $tieDirection,
        );
        return $this;
    }
}
