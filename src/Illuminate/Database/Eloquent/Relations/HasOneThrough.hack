namespace Illuminate\Database\Eloquent\Relations;

use type HH\EnumClass\Label;
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Direction, Sql};
use type HackCompat\Scalar;

/**
 * Laravel's is() runs a synchronous existence query; queries are async
 * here, so is() and isNot() return awaitables.
 *
 * ofMany(), latestOfMany() and oldestOfMany() take a typed column of the
 * related table and a direction, as HasOne's do. Laravel joins the
 * intermediate table into a grouped subquery; here the related rows are
 * ranked within each far parent, read from the intermediate row their
 * second key names, so the intermediate table's second local key must be
 * unique (its primary key, as usual).
 */
final class HasOneThrough<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as ?arraykey,
>
    extends HasOneOrManyThrough<
        TFields,
        TModel,
        TRelations,
        TParent,
        TQuery,
        TKey,
        ?TModel,
    > {
    use Concerns\SupportsDefaultModels<TModel, TParent>;

    private bool $isOneOfMany = false;

    // Whether a one-of-many rank selects the related model.
    public function isOneOfMany(): bool {
        return $this->isOneOfMany;
    }

    // The related model with the greatest (or, ascending, least) $column
    // for each far parent, ties broken by the primary key.
    public function ofMany<TValue as Scalar>(
        Label<TFields, Column<TValue>> $column,
        Direction $direction = Direction::DESC,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: the ranked subquery needs no relation name. */
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        ?string $relation = null,
    ): this {
        return $this->rankOfMany($column, $direction);
    }

    // The newest related model, by $column or by primary key.
    public function latestOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: the ranked subquery needs no relation name. */
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        ?string $relation = null,
    ): this {
        return $this->rankOfMany($column, Direction::DESC);
    }

    // The oldest related model, by $column or by primary key.
    public function oldestOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: the ranked subquery needs no relation name. */
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        ?string $relation = null,
    ): this {
        return $this->rankOfMany($column, Direction::ASC, Direction::DESC);
    }

    private function rankOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column,
        Direction $direction,
        ?Direction $tieDirection = null,
    ): this {
        $this->isOneOfMany = true;
        $this->query->whereOneOfManyPartition(
            $this->farParentOfRelatedRow(),
            $column,
            $direction,
            $tieDirection,
        );
        return $this;
    }

    // The far parent key of a related row: the first key of the
    // intermediate row its second key names.
    private function farParentOfRelatedRow(): Sql {
        return Sql::raw('(SELECT ')
            ->then(Sql::column($this->throughTable, $this->firstKey))
            ->then(Sql::raw(' FROM '))
            ->then(Sql::identifier($this->throughTable))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::column($this->throughTable, $this->secondLocalKey))
            ->then(Sql::raw(' = '))
            ->then(Sql::column($this->relatedTable(), $this->secondKey->name()))
            ->then(Sql::raw(')'));
    }

    public function initRelation(
        vec<TParent> $models,
        string $relation,
    ): vec<TParent> {
        foreach ($models as $model)
            self::setRelationOn(
                $model,
                $relation,
                $this->getDefaultFor($model),
            );
        return $models;
    }

    public function match(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        return $this->matchThrough($models, $results, $relation, true);
    }

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null)
            return $this->getDefaultFor($this->parent);
        return await $this->first() ?? $this->getDefaultFor($this->parent);
    }

    public function newRelatedInstanceFor(TParent $parent): TModel {
        return $this->query->newModelInstance();
    }

    public async function is(?TModel $model): Awaitable<bool> {
        if ($model is null || $this->getParentKey() is null) return false;
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _, _> && $model is Model<_, _, _, _, _>,
            'Expected related Eloquent models',
        );
        if (
            $related->getTable() !== $model->getTable() ||
            $related->getConnectionName() !== $model->getConnectionName()
        )
            return false;
        $key = $model->getKey();
        if (!($key is arraykey)) return false;
        return await $this->query->clone()->whereKey($key)->exists();
    }

    public async function isNot(?TModel $model): Awaitable<bool> {
        return !(await $this->is($model));
    }
}
