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
        $key = $this->getParentKey();
        $this->query->whereOneOfMany(
            $this->foreignKey,
            $column,
            $direction,
            $key is null ? vec[] : vec[$key],
        );
        return $this;
    }
}
