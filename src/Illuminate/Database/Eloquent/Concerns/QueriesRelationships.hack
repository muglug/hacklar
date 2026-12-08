namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Str, Vec};
use type HH\MemberOf;
use type Hacklar\{
    AggregateRelation,
    AggregateRelationLabel,
    RelationAggregate,
    Sql,
};

/**
 * Laravel's QueriesRelationships on the typed builder: has, whereHas,
 * doesntHave, whereRelation and the withCount/withExists/withSum family.
 * Relations are the related model's generated labels, and the related
 * query constraints are typed callbacks on the related builder; the
 * existence checks are correlated subqueries, as the relation aggregates
 * build them. Laravel's string relation paths, nested "a.b" relations and
 * morph-type filters (whereHasMorph) are left out; whereMorphedTo takes the
 * MorphTo relation.
 */
trait QueriesRelationships<TFields, TModel> {
    require extends \Illuminate\Database\Query\Builder<TFields>;

    private dict<string, RelationAggregate<TModel, mixed>>
        $aggregateProjections = dict[];

    public function withAggregate(
        RelationAggregate<TModel, mixed> ...$projections
    ): this {
        foreach ($projections as $projection) {
            $alias = $projection->alias();
            $folded = Str\lowercase($alias);
            invariant(
                !C\any(
                    static::FIELDS,
                    $name ==> Str\lowercase($name) === $folded,
                ),
                'Relation aggregate alias %s conflicts with a model column',
                $alias,
            );
            $this->aggregateProjections[$folded] = $projection;
        }
        return $this;
    }

    public function withCount(AggregateRelation<TModel> ...$relations): this {
        return $this->withAggregate(
            ...Vec\map($relations, $relation ==> $relation->count())
        );
    }

    public function withExists(AggregateRelation<TModel> ...$relations): this {
        return $this->withAggregate(
            ...Vec\map($relations, $relation ==> $relation->exists())
        );
    }

    // Rows with at least $count related rows, or with a related row count
    // matching the comparison.
    public function has(
        AggregateRelation<TModel> $relation,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        return $this->whereRaw(
            $this->relationExistence($relation->count(), $operator, $count),
        );
    }

    public function orHas(
        AggregateRelation<TModel> $relation,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        return $this->orWhereRaw(
            $this->relationExistence($relation->count(), $operator, $count),
        );
    }

    public function doesntHave(AggregateRelation<TModel> $relation): this {
        return $this->has($relation, \Hacklar\Comparison::LT, 1);
    }

    public function orDoesntHave(AggregateRelation<TModel> $relation): this {
        return $this->orHas($relation, \Hacklar\Comparison::LT, 1);
    }

    // Rows whose related rows, narrowed by $callback, match the count.
    public function whereHas<TRelatedFields, TRelated, TResult>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<TRelatedFields, TRelated>,
        ): mixed) $callback = null,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        return $this->whereRaw(
            $this->relationExistence(
                $relation->count(null, $callback),
                $operator,
                $count,
            ),
        );
    }

    public function orWhereHas<TRelatedFields, TRelated, TResult>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<TRelatedFields, TRelated>,
        ): mixed) $callback = null,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        return $this->orWhereRaw(
            $this->relationExistence(
                $relation->count(null, $callback),
                $operator,
                $count,
            ),
        );
    }

    // Laravel's whereBelongsTo: rows the related model owns through the
    // relation. Laravel guesses the relation from the model's class and also
    // takes a collection; here the relation label is required and the
    // related model is one model. The match is a related-row existence
    // check, so it also works through pivot and through tables.
    public function whereBelongsTo<TRelatedFields, TRelated, TResult>(
        TRelated $related,
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relationshipName,
        string $boolean = 'and',
    ): this {
        $scope = self::relatedKeyScope<TRelatedFields, TRelated>($related);
        return $boolean === 'or'
            ? $this->orWhereHas($relationshipName, $scope)
            : $this->whereHas($relationshipName, $scope);
    }

    public function orWhereBelongsTo<TRelatedFields, TRelated, TResult>(
        TRelated $related,
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relationshipName,
    ): this {
        return $this->whereBelongsTo($related, $relationshipName, 'or');
    }

    // Laravel's whereAttachedTo: rows attached to the related model through
    // a many-to-many relation; the same check as whereBelongsTo().
    public function whereAttachedTo<TRelatedFields, TRelated, TResult>(
        TRelated $related,
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relationshipName,
        string $boolean = 'and',
    ): this {
        return $this->whereBelongsTo($related, $relationshipName, $boolean);
    }

    public function orWhereAttachedTo<TRelatedFields, TRelated, TResult>(
        TRelated $related,
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relationshipName,
    ): this {
        return $this->whereBelongsTo($related, $relationshipName, 'or');
    }

    private static function relatedKeyScope<TRelatedFields, TRelated>(
        TRelated $related,
    ): (function(
        \Illuminate\Database\Eloquent\Builder<TRelatedFields, TRelated>,
    ): mixed) {
        $key = $related is \HackCompat\Database\EloquentModel
            ? $related->getKey()
            : null;
        if (!($key is int || $key is float || $key is string))
            throw new \InvalidArgumentException(
                'The related model must have a primary key value',
            );
        return (
            \Illuminate\Database\Eloquent\Builder<TRelatedFields, TRelated>
                $query,
        ) ==> $query->whereKey($key);
    }

    public function whereDoesntHave<TRelatedFields, TRelated, TResult>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<TRelatedFields, TRelated>,
        ): mixed) $callback = null,
    ): this {
        return
            $this->whereHas($relation, $callback, \Hacklar\Comparison::LT, 1);
    }

    public function orWhereDoesntHave<TRelatedFields, TRelated, TResult>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<TRelatedFields, TRelated>,
        ): mixed) $callback = null,
    ): this {
        return
            $this->orWhereHas($relation, $callback, \Hacklar\Comparison::LT, 1);
    }

    // Rows with a related row whose column matches the value.
    public function whereRelation<
        TRelatedFields,
        TRelated,
        TResult,
        T as \HackCompat\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        \HH\EnumClass\Label<TRelatedFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->whereHas(
            $relation,
            $query ==> $query->where($column, $value, $operator),
        );
    }

    public function orWhereRelation<
        TRelatedFields,
        TRelated,
        TResult,
        T as \HackCompat\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        \HH\EnumClass\Label<TRelatedFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orWhereHas(
            $relation,
            $query ==> $query->where($column, $value, $operator),
        );
    }

    public function whereDoesntHaveRelation<
        TRelatedFields,
        TRelated,
        TResult,
        T as \HackCompat\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        \HH\EnumClass\Label<TRelatedFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->whereDoesntHave(
            $relation,
            $query ==> $query->where($column, $value, $operator),
        );
    }

    public function orWhereDoesntHaveRelation<
        TRelatedFields,
        TRelated,
        TResult,
        T as \HackCompat\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        \HH\EnumClass\Label<TRelatedFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orWhereDoesntHave(
            $relation,
            $query ==> $query->where($column, $value, $operator),
        );
    }

    // Rows whose polymorphic relation points at the target, or whose morph
    // type is null for a null target. Laravel takes the relation's name or
    // instance and a model or class name; here the MorphTo relation and the
    // generated target.
    public function whereMorphedTo<TTarget>(
        \HackCompat\Database\MorphToRelation<TTarget> $relation,
        ?TTarget $model,
    ): this {
        return $this->whereRaw($this->morphedTo($relation, $model, false));
    }

    public function whereNotMorphedTo<TTarget>(
        \HackCompat\Database\MorphToRelation<TTarget> $relation,
        ?TTarget $model,
    ): this {
        return $this->whereRaw($this->morphedTo($relation, $model, true));
    }

    public function orWhereMorphedTo<TTarget>(
        \HackCompat\Database\MorphToRelation<TTarget> $relation,
        ?TTarget $model,
    ): this {
        return $this->orWhereRaw($this->morphedTo($relation, $model, false));
    }

    public function orWhereNotMorphedTo<TTarget>(
        \HackCompat\Database\MorphToRelation<TTarget> $relation,
        ?TTarget $model,
    ): this {
        return $this->orWhereRaw($this->morphedTo($relation, $model, true));
    }

    private function morphedTo<TTarget>(
        \HackCompat\Database\MorphToRelation<TTarget> $relation,
        ?TTarget $model,
        bool $not,
    ): Sql {
        $type = Sql::column(static::TABLE, $relation->getMorphType());
        if ($model is null)
            return $type->then(
                $not ? Sql::raw(' IS NOT NULL') : Sql::raw(' IS NULL'),
            );
        list($morphType, $key) = $relation->morphKeysFor($model);
        $foreignKey =
            Sql::column(static::TABLE, $relation->getForeignKeyName());
        if (!$not)
            return Sql::allOf(vec[
                $type->then(Sql::raw(' = '))->then(Sql::value($morphType)),
                $foreignKey->then(Sql::raw(' = '))->then(Sql::value($key)),
            ])->parens();
        // Laravel compares the type null-safely, so rows with a null type
        // are not the target.
        return Sql::raw('NOT ')->then(
            Sql::allOf(vec[
                $this->getGrammar()
                    ->whereNullSafeEquals($type, Sql::value($morphType)),
                $foreignKey->then(Sql::raw(' = '))->then(Sql::value($key)),
            ])->parens(),
        );
    }

    // EXISTS for "at least one" and NOT EXISTS for "none", as Laravel's
    // canUseExistsForExistenceCheck; otherwise the related row count.
    private function relationExistence(
        RelationAggregate<TModel, int> $count,
        \Hacklar\Comparison $operator,
        int $value,
    ): Sql {
        $subquery = $count->subquery($this->db, static::TABLE);
        if ($value === 1 && $operator === \Hacklar\Comparison::GTE)
            return $this->existenceOf($subquery);
        if ($value === 1 && $operator === \Hacklar\Comparison::LT)
            return Sql::raw('NOT ')->then($this->existenceOf($subquery));
        return $subquery->then(self::comparisonSql($operator))
            ->then(Sql::value($value));
    }

    private static function comparisonSql(\Hacklar\Comparison $operator): Sql {
        switch ($operator) {
            case \Hacklar\Comparison::EQ:
                return Sql::raw(' = ');
            case \Hacklar\Comparison::NE:
                return Sql::raw(' <> ');
            case \Hacklar\Comparison::GT:
                return Sql::raw(' > ');
            case \Hacklar\Comparison::LT:
                return Sql::raw(' < ');
            case \Hacklar\Comparison::GTE:
                return Sql::raw(' >= ');
            case \Hacklar\Comparison::LTE:
                return Sql::raw(' <= ');
        }
    }

    // Turns the (SELECT COUNT(*) ...) subquery into EXISTS (SELECT 1 ...).
    private function existenceOf(Sql $count): Sql {
        return Sql::raw('(')
            ->then($count)
            ->then(Sql::raw(' > 0)'));
    }

    public function withMin<
        TRelatedFields,
        TRelated,
        TResult,
        T as \HackCompat\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->withAggregate($relation->min($column));
    }

    public function withMax<
        TRelatedFields,
        TRelated,
        TResult,
        T as \HackCompat\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->withAggregate($relation->max($column));
    }

    public function withSum<TRelatedFields, TRelated, TResult, T as ?num>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->withAggregate($relation->sum($column));
    }

    public function withAvg<TRelatedFields, TRelated, TResult, T as ?num>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->withAggregate($relation->avg($column));
    }

}
