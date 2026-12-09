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
 * build them. Laravel's string relation paths and nested "a.b" relations
 * are left out; whereMorphedTo and the whereHasMorph family take the
 * MorphTo relation, the latter with one typed query per morph type.
 */
trait QueriesRelationships<TFields, TModel, TRelations> {
    require extends \Illuminate\Database\Query\Builder<TFields>;

    abstract public function relation<T>(
        \HH\EnumClass\Label<TRelations, T> $label,
    ): T;

    abstract public function withEager(
        \Hacklar\EagerLoad<TModel> ...$relations
    ): this;

    abstract public function withoutGlobalScope(
        \Illuminate\Database\Eloquent\GlobalScopeKey<
            TFields,
            TModel,
            TRelations,
        > $scope,
    ): this;

    private dict<string, RelationAggregate<TModel, mixed>>
        $aggregateProjections = dict[];

    public function withAggregate(
        RelationAggregate<TModel, mixed> ...$relations
    ): this {
        foreach ($relations as $projection) {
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

    public function withCount(
        \HH\EnumClass\Label<TRelations, AggregateRelation<TModel>> ...$relations
    ): this {
        $relations =
            \HH\Lib\Vec\map($relations, $label ==> $this->relation($label));
        return $this->withAggregate(
            ...Vec\map($relations, $relation ==> $relation->count())
        );
    }

    public function withExists(
        \HH\EnumClass\Label<TRelations, AggregateRelation<TModel>> ...$relation
    ): this {
        $relation =
            \HH\Lib\Vec\map($relation, $label ==> $this->relation($label));
        return $this->withAggregate(...Vec\map($relation, $r ==> $r->exists()));
    }

    // Rows with at least $count related rows, or with a related row count
    // matching the comparison.
    public function has(
        \HH\EnumClass\Label<TRelations, AggregateRelation<TModel>> $relation,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        $relation = $this->relation($relation);
        return $this->whereRaw(
            $this->relationExistence($relation->count(), $operator, $count),
        );
    }

    public function orHas(
        \HH\EnumClass\Label<TRelations, AggregateRelation<TModel>> $relation,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        $relation = $this->relation($relation);
        return $this->orWhereRaw(
            $this->relationExistence($relation->count(), $operator, $count),
        );
    }

    public function doesntHave(
        \HH\EnumClass\Label<TRelations, AggregateRelation<TModel>> $relation,
    ): this {
        return $this->has($relation, \Hacklar\Comparison::LT, 1);
    }

    public function orDoesntHave(
        \HH\EnumClass\Label<TRelations, AggregateRelation<TModel>> $relation,
    ): this {
        return $this->orHas($relation, \Hacklar\Comparison::LT, 1);
    }

    // Rows whose related rows, narrowed by $callback, match the count.
    public function whereHas<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<
                TRelatedFields,
                TRelated,
                TRelatedRelations,
            >,
        ): mixed) $callback = null,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        $relation = $this->relation($relation);
        return $this->whereRaw(
            $this->relationExistence(
                $relation->count(null, $callback),
                $operator,
                $count,
            ),
        );
    }

    public function orWhereHas<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<
                TRelatedFields,
                TRelated,
                TRelatedRelations,
            >,
        ): mixed) $callback = null,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        $relation = $this->relation($relation);
        return $this->orWhereRaw(
            $this->relationExistence(
                $relation->count(null, $callback),
                $operator,
                $count,
            ),
        );
    }

    // Laravel's withWhereHas: whereHas() and an eager load of the same
    // relation narrowed by the same callback, so only the matching related
    // models load.
    public function withWhereHas<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<
                TRelatedFields,
                TRelated,
                TRelatedRelations,
            >,
        ): mixed) $callback = null,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        $resolved = $this->relation($relation);
        $this->whereHas($relation, $callback, $operator, $count);
        return $this->withEager(
            $callback is null ? $resolved : $resolved->constrain($callback),
        );
    }

    // Laravel's whereBelongsTo: rows the related model owns through the
    // relation. Laravel guesses the relation from the model's class and also
    // takes a collection; here the relation label is required and the
    // related model is one model. The match is a related-row existence
    // check, so it also works through pivot and through tables.
    public function whereBelongsTo<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        TRelated $related,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relationshipName,
        string $boolean = 'and',
    ): this {
        $scope = self::relatedKeyScope<
            TRelatedFields,
            TRelated,
            TRelatedRelations,
        >($related);
        return $boolean === 'or'
            ? $this->orWhereHas($relationshipName, $scope)
            : $this->whereHas($relationshipName, $scope);
    }

    public function orWhereBelongsTo<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        TRelated $related,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relationshipName,
    ): this {
        return $this->whereBelongsTo($related, $relationshipName, 'or');
    }

    // Laravel's whereAttachedTo: rows attached to the related model through
    // a many-to-many relation; the same check as whereBelongsTo().
    public function whereAttachedTo<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        TRelated $related,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relationshipName,
        string $boolean = 'and',
    ): this {
        return $this->whereBelongsTo($related, $relationshipName, $boolean);
    }

    public function orWhereAttachedTo<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        TRelated $related,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relationshipName,
    ): this {
        return $this->whereBelongsTo($related, $relationshipName, 'or');
    }

    private static function relatedKeyScope<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
    >(TRelated $related): (function(
        \Illuminate\Database\Eloquent\Builder<
            TRelatedFields,
            TRelated,
            TRelatedRelations,
        >,
    ): mixed) {
        $key = $related is \HackCompat\Database\EloquentModel
            ? $related->getKey()
            : null;
        if (!($key is int || $key is float || $key is string))
            throw new \InvalidArgumentException(
                'The related model must have a primary key value',
            );
        return (
            \Illuminate\Database\Eloquent\Builder<
                TRelatedFields,
                TRelated,
                TRelatedRelations,
            > $query,
        ) ==> $query->whereKey($key);
    }

    public function whereDoesntHave<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<
                TRelatedFields,
                TRelated,
                TRelatedRelations,
            >,
        ): mixed) $callback = null,
    ): this {
        return
            $this->whereHas($relation, $callback, \Hacklar\Comparison::LT, 1);
    }

    public function orWhereDoesntHave<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        ?(function(
            \Illuminate\Database\Eloquent\Builder<
                TRelatedFields,
                TRelated,
                TRelatedRelations,
            >,
        ): mixed) $callback = null,
    ): this {
        return
            $this->orWhereHas($relation, $callback, \Hacklar\Comparison::LT, 1);
    }

    // Rows with a related row whose column matches the value.
    public function whereRelation<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        \HH\EnumClass\Label<TRelatedFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->whereHas(
            $relation,
            $query ==> $query->where($column, $value, $operator),
        );
    }

    // Laravel's withWhereRelation: whereRelation() and an eager load of the
    // relation narrowed to the related rows whose column matches.
    public function withWhereRelation<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        \HH\EnumClass\Label<TRelatedFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        $resolved = $this->relation($relation);
        $this->whereRelation($relation, $column, $value, $operator);
        return $this->withEager(
            $resolved->constrain(
                $query ==> $query->where($column, $value, $operator),
            ),
        );
    }

    public function orWhereRelation<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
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
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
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
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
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

    /**
     * Laravel's hasMorph: rows whose morph type is one of the types and
     * whose target of that type matches the count. Laravel takes the types
     * by class name and a closure for every type's query; here each
     * MorphTypeQuery carries its own typed, narrowed query, so the closure
     * argument is left out.
     */
    public function hasMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
        string $boolean = 'and',
    ): this {
        $sql =
            $this->morphExistence($relation, $types, $operator, $count, null);
        return
            $boolean === 'or' ? $this->orWhereRaw($sql) : $this->whereRaw($sql);
    }

    public function orHasMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        return $this->hasMorph($relation, $types, $operator, $count, 'or');
    }

    public function doesntHaveMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        string $boolean = 'and',
    ): this {
        return $this->hasMorph(
            $relation,
            $types,
            \Hacklar\Comparison::LT,
            1,
            $boolean,
        );
    }

    public function orDoesntHaveMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
    ): this {
        return $this->doesntHaveMorph($relation, $types, 'or');
    }

    public function whereHasMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        return $this->hasMorph($relation, $types, $operator, $count);
    }

    public function orWhereHasMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::GTE,
        int $count = 1,
    ): this {
        return $this->hasMorph($relation, $types, $operator, $count, 'or');
    }

    public function whereDoesntHaveMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
    ): this {
        return $this->doesntHaveMorph($relation, $types);
    }

    public function orWhereDoesntHaveMorph(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
    ): this {
        return $this->doesntHaveMorph($relation, $types, 'or');
    }

    /**
     * Laravel's whereMorphRelation: a target of one of the types whose
     * column matches. A column label belongs to one model, so the column
     * is named by string and compared in each type's table.
     */
    public function whereMorphRelation(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        string $column,
        \HackCompat\Scalar $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->whereRaw(
            $this->morphRelation(
                $relation,
                $types,
                $column,
                $value,
                $operator,
                false,
            ),
        );
    }

    public function orWhereMorphRelation(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        string $column,
        \HackCompat\Scalar $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orWhereRaw(
            $this->morphRelation(
                $relation,
                $types,
                $column,
                $value,
                $operator,
                false,
            ),
        );
    }

    public function whereMorphDoesntHaveRelation(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        string $column,
        \HackCompat\Scalar $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->whereRaw(
            $this->morphRelation(
                $relation,
                $types,
                $column,
                $value,
                $operator,
                true,
            ),
        );
    }

    public function orWhereMorphDoesntHaveRelation(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        string $column,
        \HackCompat\Scalar $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orWhereRaw(
            $this->morphRelation(
                $relation,
                $types,
                $column,
                $value,
                $operator,
                true,
            ),
        );
    }

    private function morphRelation(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        string $column,
        \HackCompat\Scalar $value,
        \Hacklar\Comparison $operator,
        bool $doesntHave,
    ): Sql {
        return $this->morphExistence(
            $relation,
            $types,
            $doesntHave ? \Hacklar\Comparison::LT : \Hacklar\Comparison::GTE,
            1,
            Sql::compare($column, $operator, $value),
        );
    }

    // For each type, the type column matches and the type's count
    // compares; the types are alternatives, as Laravel's nested orWhere.
    private function morphExistence(
        \HackCompat\Database\MorphToRelation<nothing> $relation,
        vec<\HackCompat\Database\MorphTypeQuery> $types,
        \Hacklar\Comparison $operator,
        int $count,
        ?Sql $extra,
    ): Sql {
        $alternatives = vec[];
        foreach ($types as $type) {
            $alias = $type->alias();
            $subquery = $type->countSql(
                static::TABLE,
                $relation->getForeignKeyName(),
                $relation->getMorphOwnerKey($alias),
                $extra,
            );
            $alternatives[] = Sql::allOf(vec[
                Sql::column(static::TABLE, $relation->getMorphType())
                    ->then(Sql::raw(' = '))
                    ->then(Sql::value($alias)),
                $this->countComparison($subquery, $operator, $count),
            ])->parens();
        }
        // No types compare a count of zero, as Laravel's where(0, ...).
        if (C\is_empty($alternatives))
            return $this->countComparison(Sql::raw('0'), $operator, $count)
                ->parens();
        return Sql::anyOf($alternatives)->parens();
    }

    // Laravel's mergeConstraintsFrom: the other query's where clauses and
    // removed global scopes.
    public function mergeConstraintsFrom<TOtherFields, TOther, TOtherRelations>(
        \Illuminate\Database\Eloquent\Builder<
            TOtherFields,
            TOther,
            TOtherRelations,
        > $from,
    ): this {
        foreach ($from->removedScopes() as $scope)
            $this->withoutGlobalScope($scope);
        return $this->mergeWheres($from->conditions());
    }

    // EXISTS for "at least one" and NOT EXISTS for "none", as Laravel's
    // canUseExistsForExistenceCheck; otherwise the related row count.
    private function relationExistence(
        RelationAggregate<TModel, int> $count,
        \Hacklar\Comparison $operator,
        int $value,
    ): Sql {
        return $this->countComparison(
            $count->subquery($this->db, static::TABLE),
            $operator,
            $value,
        );
    }

    private function countComparison(
        Sql $subquery,
        \Hacklar\Comparison $operator,
        int $value,
    ): Sql {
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
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        $relation = $this->relation($relation);
        return $this->withAggregate($relation->min($column));
    }

    public function withMax<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        $relation = $this->relation($relation);
        return $this->withAggregate($relation->max($column));
    }

    public function withSum<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as ?num,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        $relation = $this->relation($relation);
        return $this->withAggregate($relation->sum($column));
    }

    public function withAvg<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as ?num,
    >(
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): this {
        $relation = $this->relation($relation);
        return $this->withAggregate($relation->avg($column));
    }

}
