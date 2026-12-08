namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Str, Vec};

use type HH\EnumClass\Label;
use type HH\MemberOf;
use type Illuminate\Database\MultipleRecordsFoundException;
use type Hacklar\{
    AggregateRelation,
    AggregateRelationLabel,
    QueryMacro,
    QueryMacroHandler,
    RelationAggregate,
    RelationAggregateFunction,
    RelationAggregateJoin,
    RelationAggregateValues,
    ScopeExtension,
    Sql,
};
use type Illuminate\Pagination\{
    Cursor,
    CursorPaginator,
    CursorPosition,
    LengthAwarePaginator,
    Paginator,
};
type OneOfManyAggregate<TFields> =
    (MemberOf<TFields, \Hacklar\NamedColumn>, \Hacklar\Direction);
type OneOfManyConstraint = shape(
    'partition' => string,
    'order' => \Hacklar\Sql,
    'predicates' => vec<\Hacklar\Sql>,
    'winnerPredicate' => \Hacklar\Sql,
);

case type AfterQueryResult<TModel> = ?vec<TModel> | Awaitable<?vec<TModel>>;
type AfterQueryCallback<TModel> = (function(
    vec<TModel>,
): AfterQueryResult<TModel>);

abstract class Builder<TFields, TModel>
    extends \Illuminate\Database\Query\Builder<TFields> {
    abstract const vec<string> PRIMARY_KEY;
    const vec<string> UPDATE_FIELDS = vec[];
    const dict<string, string> ENCRYPTED = dict[];
    abstract protected function newModelFromBuilder(
        \HackCompat\RawRow $row,
    ): Awaitable<TModel>;
    protected function newModelFromBuilderWithAggregates(
        \HackCompat\RawRow $_row,
        RelationAggregateValues $_aggregates,
    ): Awaitable<TModel> {
        throw new \LogicException(
            'The query builder must implement relationship aggregate hydration',
        );
    }
    abstract public function getModel(): TModel;
    // A new, unsaved model; generated queries add a typed attributes argument.
    abstract public function newModelInstance(): TModel;
    abstract protected function getDefaultPerPage(): int;
    abstract protected function getModelAttributes(
        TModel $model,
    ): \HackCompat\RawRow;

    private dict<string, vec<\Hacklar\EagerLoad<TModel>>> $eagerLoad = dict[];
    private dict<string, RelationAggregate<TModel, mixed>>
        $aggregateProjections = dict[];
    private dict<string, GlobalScope<TFields, TModel>> $scopes = dict[];
    private vec<string> $removedScopes = vec[];
    private bool $applyingScopes = false;
    private dict<string, QueryMacroHandler<TFields, TModel>> $localMacros =
        dict[];
    private vec<AfterQueryCallback<TModel>> $afterQueryCallbacks = vec[];
    private ?(function(Builder<TFields, TModel>): Awaitable<int>) $onDelete =
        null;
    private ?OneOfManyConstraint $oneOfMany = null;

    public function with(\Hacklar\EagerLoad<TModel> ...$relations): this {
        foreach ($relations as $relation) {
            $name = $relation->name();
            $this->eagerLoad[$name] ??= vec[];
            $this->eagerLoad[$name][] = $relation;
        }
        return $this;
    }

    public function without(
        \Hacklar\NamedRelation<TModel> ...$relations
    ): this {
        foreach ($relations as $relation)
            unset($this->eagerLoad[$relation->name()]);
        return $this;
    }

    public function withOnly(\Hacklar\EagerLoad<TModel> ...$relations): this {
        $this->eagerLoad = dict[];
        return $this->with(...$relations);
    }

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
        ?(function(Builder<TRelatedFields, TRelated>): mixed) $callback = null,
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
        ?(function(Builder<TRelatedFields, TRelated>): mixed) $callback = null,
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

    public function whereDoesntHave<TRelatedFields, TRelated, TResult>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        ?(function(Builder<TRelatedFields, TRelated>): mixed) $callback = null,
    ): this {
        return
            $this->whereHas($relation, $callback, \Hacklar\Comparison::LT, 1);
    }

    public function orWhereDoesntHave<TRelatedFields, TRelated, TResult>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        ?(function(Builder<TRelatedFields, TRelated>): mixed) $callback = null,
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
        Label<TRelatedFields, \Hacklar\Column<T>> $column,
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
        Label<TRelatedFields, \Hacklar\Column<T>> $column,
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
        Label<TRelatedFields, \Hacklar\Column<T>> $column,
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
        Label<TRelatedFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orWhereDoesntHave(
            $relation,
            $query ==> $query->where($column, $value, $operator),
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

    public function withGlobalScope(
        string $identifier,
        GlobalScope<TFields, TModel> $scope,
    ): this {
        $this->scopes[$identifier] = $scope;
        if ($scope is ScopeExtension<_, _>) {
            $scope->extend(
                $this,
                ($builder, $columns) ==> $builder->updateFields($columns),
            );
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Builder macro registration is fluent. */
    public function macro<TArguments, TResult>(
        QueryMacro<TFields, TModel, TArguments, TResult> $macro,
        (function(
            Builder<TFields, TModel>,
            TArguments,
        ): Awaitable<TResult>) $callback,
    ): this {
        invariant($macro->name() !== '', 'A query macro requires a name');
        $this->localMacros[$macro->name()] = $macro->handler($callback);
        return $this;
    }

    public function getMacro(
        string $name,
    ): ?QueryMacroHandler<TFields, TModel> {
        return $this->localMacros[$name] ?? null;
    }

    public function hasMacro(string $name): bool {
        return C\contains_key($this->localMacros, $name);
    }

    public async function callMacro<TArguments, TResult>(
        QueryMacro<TFields, TModel, TArguments, TResult> $macro,
        TArguments $arguments,
    ): Awaitable<TResult> {
        $callback = $this->getMacro($macro->name());
        if ($callback is null)
            throw new \BadMethodCallException(
                'Unknown query macro '.$macro->name(),
            );
        return $macro->result(await $callback($this, $arguments));
    }

    public function withoutGlobalScope(
        GlobalScopeKey<TFields, TModel> $scope,
    ): this {
        $identifier = $scope is string ? $scope : \get_class($scope);
        unset($this->scopes[$identifier]);
        $this->removedScopes[] = $identifier;
        return $this;
    }

    public function withoutGlobalScopes(
        ?vec<GlobalScopeKey<TFields, TModel>> $scopes = null,
    ): this {
        foreach ($scopes ?? Vec\keys($this->scopes) as $scope)
            $this->withoutGlobalScope($scope);
        return $this;
    }

    public function withoutGlobalScopesExcept(
        vec<string> $scopes = vec[],
    ): this {
        return $this->withoutGlobalScopes(
            Vec\diff(Vec\keys($this->scopes), $scopes),
        );
    }

    public function removedScopes(): vec<string> {
        return $this->removedScopes;
    }

    public function hasNamedScope(string $scope): bool {
        $model = $this->getModel();
        return $model is Model<_, _, _, _> && $model->hasNamedScope($scope);
    }

    public function callNamedScope<<<__Enforceable>> reify TOwner as TModel>(
        string $name,
        (function(TOwner, this): mixed) $scope,
    ): this {
        $model = $this->getModel();
        if (!($model is TOwner)) {
            throw new \InvalidArgumentException(
                'The query model does not own the named scope '.$name,
            );
        }
        if (!$this->hasNamedScope($name)) {
            throw new \InvalidArgumentException(
                'The model method '.$name.' is not a local scope',
            );
        }
        return $this->callScope($query ==> $scope($model, $query));
    }

    public function scopes((function(this): mixed) ...$scopes): this {
        foreach ($scopes as $scope)
            $this->callScope($scope);
        return $this;
    }

    // Groups the scope's clauses, so an OR inside a scope stays inside it.
    public function callScope((function(this): mixed) $scope): this {
        $original = $this->conditions();
        $this->setConditions(vec[]);
        $scope($this);
        $added = $this->conditions();
        $this->setConditions($original);
        if (C\is_empty($added)) return $this;
        return $this->condition(\Hacklar\Sql::allOf($added)->parens());
    }

    <<__Override>>
    public function applyBeforeQueryCallbacks(): this {
        return $this->applyScopes();
    }

    public function applyScopes(): this {
        $self = parent::applyBeforeQueryCallbacks();
        if ($self->applyingScopes || C\is_empty($self->scopes)) return $self;
        $builder = clone $self;
        $builder->applyingScopes = true;
        $original = $builder->conditions();
        $builder->setConditions(vec[]);
        foreach ($self->scopes as $identifier => $scope) {
            if (!C\contains_key($builder->scopes, $identifier)) continue;
            if ($scope is Scope<_, _>) {
                $scope->apply($builder, $self->getModel());
            } else {
                $scope($builder);
            }
        }
        $added = $builder->conditions();
        $builder->setConditions($original);
        // Global scopes constrain the candidates before the winner is selected.
        $winner = $builder->oneOfMany;
        if (!C\is_empty($added)) {
            $scoped = \Hacklar\Sql::allOf($added)->parens();
            if ($winner is nonnull) {
                $winner['predicates'][] = $scoped;
                $builder->oneOfMany = $winner;
            } else {
                $builder->setConditions(Vec\concat($original, vec[$scoped]));
            }
        }
        // The clone already contains these conditions.
        $builder->scopes = dict[];
        $builder->applyingScopes = false;
        return $builder;
    }

    public async function pluckJson<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
    ): Awaitable<vec<mixed>> {
        $projection = \Hacklar\JsonQuery::projection(
            $this->db->dialect(),
            $this->document($key),
            $path,
        )
            ->then(\Hacklar\Sql::raw(' AS lara_json_value'));
        $builder = $this->applyScopes();
        $result = await $builder->read($builder->select($projection));
        $values = vec[];
        foreach ($result['rows'] as $row) {
            $json = $row['lara_json_value'] ?? null;
            $values[] = $json is null
                ? null
                : \json_decode(
                    $json as string,
                    true,
                    512,
                    \JSON_FB_HACK_ARRAYS,
                );
        }
        return $values;
    }

    public function whereInQuery<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \HackCompat\Database\ReportQuery $query,
    ): this {
        return $this->whereInSubquery($key, $query->toSql());
    }

    public function relatedKeys<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Sql {
        $builder = $this->applyScopes();
        invariant(
            !$builder->locking,
            'A related-model predicate cannot lock rows',
        );
        $selected = $builder->select(
            \Hacklar\Sql::identifier($this->column($key)->name()),
        );
        // MySQL requires a derived table if a subquery used by IN has a LIMIT.
        return $builder->take is null
            ? $selected
            : \Hacklar\Sql::raw('SELECT * FROM ')->then($selected->parens())
                ->then(\Hacklar\Sql::raw(' AS related_keys'));
    }

    public function whereOneOfMany<
        TGroup as ?arraykey,
        TValue as \HackCompat\Scalar,
    >(
        \Hacklar\Column<TGroup> $group,
        ?Label<TFields, \Hacklar\Column<TValue>> $rank,
        \Hacklar\Direction $direction,
        ?vec<TGroup> $keys,
        ?\Hacklar\Direction $tieDirection = null,
        ?Sql $candidateConstraint = null,
    ): this {
        if ($rank is null) {
            return $this->constrainOneOfMany(
                $group,
                $keys,
                dict[],
                $direction,
                $candidateConstraint,
            );
        }
        return $this->constrainOneOfMany(
            $group,
            $keys,
            dict[$this->column($rank)->name() => $direction],
            $tieDirection ?? $direction,
            $candidateConstraint,
        );
    }

    public function whereOneOfManyColumns<TGroup as ?arraykey>(
        \Hacklar\Column<TGroup> $group,
        vec<TGroup> $keys,
        vec<OneOfManyAggregate<TFields>> $columns,
        ?Sql $candidateConstraint = null,
        ?(function(this): mixed) $candidates = null,
    ): void {
        $directions = dict[];
        foreach ($columns as list($column, $direction))
            $directions[$column->name()] = $direction;
        if ($candidates is nonnull) {
            $filter = $this->oneOfManyCandidateFilter($candidates);
            if ($filter is nonnull) {
                $candidateConstraint = $candidateConstraint is null
                    ? $filter
                    : Sql::allOf(vec[$candidateConstraint, $filter]);
            }
        }
        $this->constrainOneOfMany(
            $group,
            $keys,
            $directions,
            \Hacklar\Direction::DESC,
            $candidateConstraint,
        );
    }

    private function oneOfManyCandidateFilter(
        (function(this): mixed) $scope,
    ): ?Sql {
        $clauses = $this->grouped($candidate ==> {
            $result = $scope($candidate);
            invariant(
                !($result is Awaitable<_>),
                'One-of-many candidate callbacks must be synchronous',
            );
            invariant(
                $candidate->oneOfMany === $this->oneOfMany &&
                    $candidate->orders === $this->orders &&
                    $candidate->orderExpressions === $this->orderExpressions &&
                    $candidate->take === $this->take &&
                    $candidate->skip === $this->skip &&
                    $candidate->locking === $this->locking &&
                    $candidate->useWritePdo === $this->useWritePdo &&
                    $candidate->eagerLoad === $this->eagerLoad &&
                    $candidate->aggregateProjections ===
                        $this->aggregateProjections &&
                    $candidate->scopes === $this->scopes &&
                    $candidate->removedScopes === $this->removedScopes &&
                    $candidate->localMacros === $this->localMacros &&
                    $candidate->afterQueryCallbacks ===
                        $this->afterQueryCallbacks &&
                    $candidate->onDelete === $this->onDelete,
                'A one-of-many candidate callback can only add predicates',
            );
            return $candidate;
        });
        return C\is_empty($clauses) ? null : Sql::allOf($clauses)->parens();
    }

    private function constrainOneOfMany<TGroup as ?arraykey>(
        \Hacklar\Column<TGroup> $group,
        ?vec<TGroup> $keys,
        dict<string, \Hacklar\Direction> $directions,
        \Hacklar\Direction $tieDirection,
        ?Sql $candidateConstraint,
    ): this {
        invariant(
            !C\is_empty(static::PRIMARY_KEY),
            'One-of-many needs a primary key',
        );
        foreach (static::PRIMARY_KEY as $primary)
            $directions[$primary] ??= $tieDirection;
        $orders = vec[];
        $required = vec[];
        foreach ($directions as $field => $sort) {
            $present =
                \Hacklar\Sql::compare($field, \Hacklar\Comparison::NE, null);
            // Keep the best prefix even when it has no non-null next rank.
            $orders[] = $present->parens()->then(\Hacklar\Sql::raw(' DESC'));
            $orders[] = \Hacklar\Sql::identifier($field)->then(
                $sort === \Hacklar\Direction::ASC
                    ? \Hacklar\Sql::raw(' ASC')
                    : \Hacklar\Sql::raw(' DESC'),
            );
            $required[] = $present;
        }
        $partition = $group->name();
        $predicates =
            $keys is null ? vec[] : vec[Sql::inList($partition, $keys)];
        if ($candidateConstraint is nonnull)
            $predicates[] = $candidateConstraint;
        $this->oneOfMany = shape(
            'partition' => $partition,
            'order' => \Hacklar\Sql::join($orders, \Hacklar\Sql::raw(', ')),
            'predicates' => $predicates,
            'winnerPredicate' => \Hacklar\Sql::allOf($required),
        );
        return $this;
    }

    <<__Override>>
    protected function predicate(): \Hacklar\Sql {
        $conditions = $this->conditions();
        $predicate = \Hacklar\Sql::allOf($conditions);
        $winner = $this->oneOfMany;
        if ($winner is null) return $predicate;
        $primary = \Hacklar\Sql::join(
            Vec\map(static::PRIMARY_KEY, \Hacklar\Sql::identifier<>),
            \Hacklar\Sql::raw(', '),
        );
        $selected = $this->oneOfManyRows($winner, $primary);
        $matches = (
            C\count(static::PRIMARY_KEY) === 1 ? $primary : $primary->parens()
        )->then(\Hacklar\Sql::raw(' IN '))
            ->then($selected->parens());
        return C\is_empty($conditions)
            ? $matches
            : \Hacklar\Sql::allOf(vec[$matches, $predicate->parens()]);
    }

    <<__Override>>
    protected function fromWhere(): \Hacklar\Sql {
        $winner = $this->oneOfMany;
        if ($winner is null || $this->locking)
            return $this->fromPredicate($this->predicate());
        return \Hacklar\Sql::raw(' FROM ')
            ->then(
                $this->oneOfManyRows($winner, $this->modelColumns())->parens(),
            )
            ->then(\Hacklar\Sql::raw(' AS '))
            ->then(\Hacklar\Sql::identifier(static::TABLE))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then(\Hacklar\Sql::allOf($this->conditions()));
    }

    private function oneOfManyRows(
        OneOfManyConstraint $winner,
        \Hacklar\Sql $projection,
    ): \Hacklar\Sql {
        return $this->rankedRows(
            $projection,
            \Hacklar\Sql::identifier($winner['partition']),
            $winner['order'],
            $this->fromPredicate(\Hacklar\Sql::allOf($winner['predicates'])),
            $winner['winnerPredicate'],
        );
    }

    public function relationAggregateSql(
        RelationAggregateFunction $function,
        ?string $field,
        string $parentTable,
        string $parentKey,
        string $relatedKey,
        ?RelationAggregateJoin $join,
    ): Sql {
        if ($field is nonnull) {
            invariant(
                !C\contains_key(static::ENCRYPTED, $field),
                'Cannot aggregate encrypted columns',
            );
        }
        $builder = $this->applyScopes();
        // Keep the related builder's own table visible to its scoped predicates.
        $related = $parentTable === '__hacklar_related'
            ? '__hacklar_target'
            : '__hacklar_related';
        $pivot = $parentTable === '__hacklar_pivot'
            ? '__hacklar_link'
            : '__hacklar_pivot';
        $fields = vec[Sql::identifier($relatedKey)];
        if ($field is nonnull && $field !== $relatedKey)
            $fields[] = Sql::identifier($field);
        $relatedRows = Sql::raw('SELECT ')
            ->then(Sql::join($fields, Sql::raw(', ')))
            ->then($builder->fromWhere());
        $from = Sql::raw(' FROM ')->then($relatedRows->parens())
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier($related));
        $match = \Hacklar\Sql::column($related, $relatedKey);
        $filters = vec[];
        if ($join is nonnull) {
            $from = $from->then(Sql::raw(' INNER JOIN '))
                ->then(Sql::identifier($join['table']))
                ->then(Sql::raw(' AS '))
                ->then(Sql::identifier($pivot))
                ->then(Sql::raw(' ON '))
                ->then($match)
                ->then(Sql::raw(' = '))
                ->then(\Hacklar\Sql::column($pivot, $join['foreign']));
            $match = \Hacklar\Sql::column($pivot, $join['local']);
            $discriminator = $join['discriminator'] ?? null;
            if ($discriminator is nonnull) {
                list($column, $value) = $discriminator;
                $filters[] = \Hacklar\Sql::column($pivot, $column)
                    ->then(Sql::raw(' = '))
                    ->then(Sql::value($value));
            }
        }
        $filters[] = $match->then(Sql::raw(' = '))
            ->then(\Hacklar\Sql::column($parentTable, $parentKey));
        $expression = Sql::raw('1');
        if ($function !== RelationAggregateFunction::Exists) {
            switch ($function) {
                case RelationAggregateFunction::Count:
                    $operation = Sql::raw('COUNT');
                    break;
                case RelationAggregateFunction::Min:
                    $operation = Sql::raw('MIN');
                    break;
                case RelationAggregateFunction::Max:
                    $operation = Sql::raw('MAX');
                    break;
                case RelationAggregateFunction::Sum:
                    $operation = Sql::raw('SUM');
                    break;
                case RelationAggregateFunction::Avg:
                    $operation = Sql::raw('AVG');
                    break;
                case RelationAggregateFunction::Exists:
                    invariant_violation('Exists projects a row');
            }
            $column = $field is null
                ? Sql::raw('*')
                : \Hacklar\Sql::column($related, $field);
            $expression = $operation->then($column->parens());
        }
        $subquery = Sql::raw('SELECT ')->then($expression)
            ->then($from)
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::allOf($filters));
        if ($builder->take is nonnull) {
            $subquery = $subquery->then(Sql::raw(' LIMIT '))
                ->then(Sql::value($builder->take));
            $offset = $builder->skip ?? 0;
            if ($offset > 0) {
                $subquery = $subquery->then(Sql::raw(' OFFSET '))
                    ->then(Sql::value($offset));
            }
        }
        return $function === RelationAggregateFunction::Exists
            ? Sql::raw('EXISTS ')->then($subquery->parens())
            : $subquery->parens();
    }

    protected async function selectFields(
        vec<string> $names,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        $fields = vec[];
        foreach ($names as $name)
            $fields[] = \Hacklar\Sql::identifier($name);
        $builder = $this->applyScopes();
        $result = await $builder->read(
            $builder->select(
                \Hacklar\Sql::join($fields, \Hacklar\Sql::raw(', ')),
            ),
        );
        return $result['rows'];
    }

    public function toSql(): \Hacklar\Sql {
        return $this->applyScopes()->selectModel();
    }

    private function modelColumns(): \Hacklar\Sql {
        $fields = vec[];
        foreach (static::FIELDS as $name)
            $fields[] = \Hacklar\Sql::identifier($name);
        return \Hacklar\Sql::join($fields, \Hacklar\Sql::raw(', '));
    }

    private function projectedModelColumns(): Sql {
        $columns = vec[$this->modelColumns()];
        foreach ($this->aggregateProjections as $projection)
            $columns[] = $projection->toSql($this->db, static::TABLE);
        return Sql::join($columns, Sql::raw(', '));
    }

    private function selectModel(): Sql {
        return $this->select($this->projectedModelColumns());
    }

    public async function hydrate(
        vec<\HackCompat\RawRow> $items,
    ): Awaitable<vec<TModel>> {
        $models = vec[];
        foreach ($items as $item) {
            $aggregates = dict[];
            foreach ($this->aggregateProjections as $projection) {
                $alias = $projection->alias();
                if (!C\contains_key($item, $alias)) continue;
                $raw = $item[$alias];
                $aggregates[$alias] =
                    shape('raw' => $raw, 'value' => $projection->read($raw));
                unset($item[$alias]);
            }
            $models[] = await (
                C\is_empty($aggregates)
                    ? $this->newModelFromBuilder($item)
                    : $this->newModelFromBuilderWithAggregates(
                        $item,
                        $aggregates,
                    )
            );
        }
        if (
            C\count($models) > 1 &&
            \Illuminate\Database\Eloquent\Model::preventsLazyLoading()
        ) {
            foreach ($models as $model) {
                if ($model is \Illuminate\Database\Eloquent\Model<_, _, _, _>)
                    $model->preventsLazyLoading = true;
            }
        }
        return $models;
    }

    public async function getModels(): Awaitable<vec<TModel>> {
        $result = await $this->read($this->selectModel());
        return await $this->hydrate($result['rows']);
    }

    public function get(): Awaitable<vec<TModel>> {
        return $this->getModelsWithRelations($this->applyScopes());
    }

    private async function getModelsWithRelations(
        Builder<TFields, TModel> $query,
    ): Awaitable<vec<TModel>> {
        return await $this->applyAfterQueryCallbacks(
            await $query->eagerLoadRelations(await $query->getModels()),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] After-query callback registration is fluent. */
    public function afterQuery(AfterQueryCallback<TModel> $callback): this {
        $this->afterQueryCallbacks[] = $callback;
        return $this;
    }

    public async function applyAfterQueryCallbacks(
        vec<TModel> $models,
    ): Awaitable<vec<TModel>> {
        foreach ($this->afterQueryCallbacks as $callback) {
            $result = $callback($models);
            if ($result is Awaitable<_>) $result = await $result;
            if ($result is nonnull) $models = $result;
        }
        return $models;
    }

    public async function eagerLoadRelations(
        vec<TModel> $models,
    ): Awaitable<vec<TModel>> {
        if (C\is_empty($models) || C\is_empty($this->eagerLoad)) return $models;
        $state = new \Hacklar\EagerLoadState();
        foreach ($this->eagerLoad as $selections)
            await $state->loadSelections($this->db, $models, $selections);
        return $models;
    }

    public async function first(): Awaitable<?TModel> {
        $models = await $this->limit(1, $this->skip ?? 0)->get();
        return $models[0] ?? null;
    }

    public async function firstOrFail(): Awaitable<TModel> {
        return $this->requireModel(await $this->first());
    }

    public async function sole(): Awaitable<TModel> {
        $models = await $this->limit(2, $this->skip ?? 0)->get();
        $count = C\count($models);
        if ($count > 1) throw new MultipleRecordsFoundException($count);
        return $this->requireModel(C\first($models));
    }

    protected function requireModel(
        ?TModel $model,
        MissingModelIds $ids = vec[],
    ): TModel {
        if ($model is null) {
            throw (new ModelNotFoundException())->setModel(
                \get_class($this->getModel()),
                $ids,
            );
        }
        return $model;
    }

    public async function firstPerGroup<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<vec<TModel>> {
        $builder = $this->applyScopes();
        invariant(
            !C\is_empty($builder->orders) &&
                $builder->take is null &&
                !$builder->locking,
            'Grouped first rows require ordering and an unlocked query without a limit',
        );
        $fields = vec[];
        foreach (static::FIELDS as $name)
            $fields[] = \Hacklar\Sql::identifier($name);
        $projection = \Hacklar\Sql::join($fields, \Hacklar\Sql::raw(', '));
        $sql = $builder->rankedRows(
            $projection,
            \Hacklar\Sql::identifier($builder->column($key)->name()),
            $builder->orderSql(),
            $builder->fromWhere(),
        );
        if (!C\is_empty($builder->aggregateProjections)) {
            $sql = Sql::raw('SELECT ')->then($builder->projectedModelColumns())
                ->then(Sql::raw(' FROM '))
                ->then($sql->parens())
                ->then(Sql::raw(' AS '))
                ->then(Sql::identifier(static::TABLE));
        }
        $rows = await $builder->read($sql);
        return await $this->applyAfterQueryCallbacks(
            await $builder->eagerLoadRelations(
                await $builder->hydrate($rows['rows']),
            ),
        );
    }

    private function rankedRows(
        \Hacklar\Sql $projection,
        \Hacklar\Sql $partition,
        \Hacklar\Sql $order,
        \Hacklar\Sql $from,
        ?\Hacklar\Sql $winnerPredicate = null,
    ): \Hacklar\Sql {
        $rank = '__lara_relation_rank';
        while (C\contains(static::FIELDS, $rank))
            $rank .= '_';
        $rankField = \Hacklar\Sql::identifier($rank);
        $inner = \Hacklar\Sql::raw('SELECT ')
            ->then(
                $winnerPredicate is null ? $projection : $this->modelColumns(),
            )
            ->then(\Hacklar\Sql::raw(', ROW_NUMBER() OVER (PARTITION BY '))
            ->then($partition)
            ->then(\Hacklar\Sql::raw(' ORDER BY '))
            ->then($order)
            ->then(\Hacklar\Sql::raw(') AS '))
            ->then($rankField)
            ->then($from);
        $selected = \Hacklar\Sql::raw('SELECT ')->then($projection)
            ->then(\Hacklar\Sql::raw(' FROM '))
            ->then($inner->parens())
            ->then(\Hacklar\Sql::raw(' AS ranked_relations WHERE '))
            ->then($rankField)
            ->then(\Hacklar\Sql::raw(' = 1'));
        return $winnerPredicate is null
            ? $selected
            : $selected->then(\Hacklar\Sql::raw(' AND '))
                ->then($winnerPredicate->parens());
    }

    public async function paginate(
        ?int $perPage = null,
        string $pageName = 'page',
        ?int $page = null,
        ?int $total = null,
    ): Awaitable<LengthAwarePaginator<TModel>> {
        $page = $this->paginationPage($pageName, $page);
        $perPage = $this->paginationSize($perPage);
        $offset = self::paginationOffset($page, $perPage);
        $builder = $this->applyScopes();
        if ($total is null) $total = await $builder->count();
        $models = vec[];
        if ($total !== 0)
            $models = await $this->getModelsWithRelations(
                $builder->limit($perPage, $offset),
            );
        return new LengthAwarePaginator($models, $total, $perPage, $page, shape(
            'path' => Paginator::resolveCurrentPath(),
            'pageName' => $pageName,
        ));
    }

    public async function simplePaginate(
        ?int $perPage = null,
        string $pageName = 'page',
        ?int $page = null,
    ): Awaitable<Paginator<TModel>> {
        $page = $this->paginationPage($pageName, $page);
        $perPage = $this->paginationSize($perPage);
        invariant($perPage < \PHP_INT_MAX, 'Page size too large');
        $builder = $this->applyScopes();
        $models = await $this->getModelsWithRelations(
            $builder->limit(
                $perPage + 1,
                self::paginationOffset($page, $perPage),
            ),
        );
        return new Paginator($models, $perPage, $page, shape(
            'path' => Paginator::resolveCurrentPath(),
            'pageName' => $pageName,
        ));
    }

    private function paginationPage(string $pageName, ?int $page): int {
        return $page is null || $page === 0
            ? Paginator::resolveCurrentPage($pageName)
            : ($page < 1 ? 1 : $page);
    }

    // forPage's offset, (page - 1) * perPage, refusing one that overflows.
    private static function paginationOffset(int $page, int $perPage): int {
        invariant(
            $page > 0 &&
                $perPage > 0 &&
                $page - 1 <= \HH\Lib\Math\int_div(\PHP_INT_MAX, $perPage),
            'Invalid pagination bounds',
        );
        return ($page - 1) * $perPage;
    }

    private function paginationSize(?int $perPage): int {
        return $perPage is null || $perPage === 0
            ? $this->getDefaultPerPage()
            : $perPage;
    }

    // Finish the order with a unique column so equal sort values page consistently.
    public async function cursorPaginate(
        ?int $perPage = null,
        string $cursorName = 'cursor',
        ?CursorPosition $cursor = null,
    ): Awaitable<CursorPaginator<TModel>> {
        $perPage = $this->paginationSize($perPage);
        $builder = $this->applyScopes();
        if (C\is_empty($builder->orders)) {
            foreach (static::PRIMARY_KEY as $key)
                $builder->orders[$key] = \Hacklar\Direction::ASC;
        }
        invariant(
            $perPage > 0 &&
                $perPage < \PHP_INT_MAX &&
                !C\is_empty($builder->orders) &&
                C\is_empty($builder->orderExpressions),
            'Cursor pagination requires column ordering and a positive size',
        );
        $page = (clone $builder)->limit($perPage + 1);
        if ($cursor is string) {
            $cursor = Cursor::fromEncoded($cursor);
        } else if ($cursor is null) {
            $cursor = CursorPaginator::resolveCurrentCursor($cursorName);
        }
        $columns = Vec\keys($builder->orders);
        if ($cursor is nonnull) {
            $previous = $cursor->pointsToPreviousItems();
            $values = $cursor->parameters($columns);
            $alternatives = vec[];
            $equal = vec[];
            foreach ($builder->orders as $column => $direction) {
                $ascending =
                    ($direction === \Hacklar\Direction::ASC) !== $previous;
                $value = $values[C\count($equal)];
                invariant($value is nonnull, 'Cursor columns must be non-null');
                $clause = $equal;
                $clause[] = \Hacklar\Sql::compare(
                    $column,
                    $ascending
                        ? \Hacklar\Comparison::GT
                        : \Hacklar\Comparison::LT,
                    $value,
                );
                $alternatives[] = \Hacklar\Sql::allOf($clause);
                $equal[] = \Hacklar\Sql::compare(
                    $column,
                    \Hacklar\Comparison::EQ,
                    $value,
                );
                $page->orders[$column] = $ascending
                    ? \Hacklar\Direction::ASC
                    : \Hacklar\Direction::DESC;
            }
            $page = $page->condition(\Hacklar\Sql::anyOf($alternatives));
        }
        return new CursorPaginator<TModel>(
            await $this->getModelsWithRelations($page),
            $perPage,
            $cursor,
            shape(
                'path' => Paginator::resolveCurrentPath(),
                'cursorName' => $cursorName,
                'parameters' => $columns,
                'parameterResolver' => $model ==>
                    $builder->getModelAttributes($model),
            ),
        );
    }

    private function writePredicate(): \Hacklar\Sql {
        if ($this->take is null && ($this->skip ?? 0) === 0)
            return $this->predicate();
        $keys = \HH\Lib\Vec\map(
            static::PRIMARY_KEY,
            $key ==> \Hacklar\Sql::identifier($key),
        );
        invariant(!C\is_empty($keys), 'A limited write requires a primary key');
        $columns = \Hacklar\Sql::join($keys, \Hacklar\Sql::raw(', '));
        $selected = $this->select($columns);
        return (C\count($keys) === 1 ? $columns : $columns->parens())
            ->then(\Hacklar\Sql::raw(' IN (SELECT * FROM '))
            ->then($selected->parens())
            ->then(\Hacklar\Sql::raw(' AS lara_write_rows)'));
    }

    public async function touch<TColumn as ?string>(
        ?Label<TFields, \Hacklar\Column<TColumn>> $column = null,
    ): Awaitable<?int> {
        $model = $this->getModel();
        if (!($model is Model<_, _, _, _>)) return null;
        if ($column is null) {
            if (!$model->usesTimestamps()) return null;
            $name = $model->getUpdatedAtColumn();
            if ($name is null || !$this->isWritableTimestampColumn($name))
                return null;
        } else {
            $name = $this->column($column)->name();
            if (!$this->isWritableTimestampColumn($name)) {
                throw new \InvalidArgumentException(
                    'Cannot touch timestamp column '.$name,
                );
            }
        }
        $time = $model->freshTimestampString();
        return await $this->applyScopes()->writeFields(dict[$name => $time]);
    }

    private function isWritableTimestampColumn(string $column): bool {
        return C\contains(static::UPDATE_FIELDS, $column) &&
            !C\contains_key(static::ENCRYPTED, $column);
    }

    protected function addUpdatedAtColumn(
        dict<string, \HackCompat\Scalar> $values,
    ): dict<string, \HackCompat\Scalar> {
        $model = $this->getModel();
        if (!($model is Model<_, _, _, _>) || !$model->usesTimestamps())
            return $values;
        $column = $model->getUpdatedAtColumn();
        if (
            $column is nonnull &&
            $this->isWritableTimestampColumn($column) &&
            !C\contains_key($values, $column)
        ) {
            $values[$column] = $model->freshTimestampString();
        }
        return $values;
    }

    protected async function updateFields(
        dict<string, \HackCompat\Scalar> $values,
    ): Awaitable<int> {
        $builder = $this->applyScopes();
        return
            await $builder->writeFields($builder->addUpdatedAtColumn($values));
    }

    public async function compareAndUpdateColumn<T as \HackCompat\Scalar>(
        MemberOf<TFields, \Hacklar\Column<T>> $column,
        string $identifier,
        string $expected,
        T $replacement,
    ): Awaitable<?dict<string, \HackCompat\Scalar>> {
        $keys = static::PRIMARY_KEY;
        invariant(
            C\count($keys) === 1,
            'A compare-and-swap requires a single primary key',
        );
        $name = $column->name();
        invariant(
            C\contains(static::UPDATE_FIELDS, $name) &&
                !C\contains_key(static::ENCRYPTED, $name),
            'A conditional update requires a writable unencrypted column',
        );
        $field = Sql::identifier($name);
        $match = $this->db->dialect() === \Hacklar\Dialect::MYSQL
            ? Sql::raw('BINARY ')->then($field)
            : $field->then(Sql::raw(' COLLATE BINARY'));
        $predicate = $match->then(Sql::raw(' = '))->then(Sql::value($expected));

        $query = $this->whereRaw(
            Sql::compare($keys[0], \Hacklar\Comparison::EQ, $identifier),
        )
            ->applyScopes();
        $values = $query->addUpdatedAtColumn(
            dict[$name => $column->write($replacement)],
        );
        return await $query->writeFields($values, $predicate) === 1
            ? $values
            : null;
    }

    private async function writeFields(
        dict<string, \HackCompat\Scalar> $values,
        ?Sql $expected = null,
    ): Awaitable<int> {
        $predicate = $this->writePredicate();
        if ($expected is nonnull)
            $predicate = Sql::allOf(vec[$predicate, $expected]);
        $sql = \Hacklar\Sql::raw('UPDATE ')
            ->then(\Hacklar\Sql::identifier(static::TABLE))
            ->then(\Hacklar\Sql::raw(' SET '))
            ->then(\Hacklar\Writes::assignments($values))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then($predicate);
        $r = await $this->db->execute($sql);
        return $r['affected'];
    }

    public function onDelete(
        (function(Builder<TFields, TModel>): Awaitable<int>) $callback,
    ): void {
        $this->onDelete = $callback;
    }

    protected function deleteRows(): Awaitable<int> {
        $callback = $this->onDelete;
        return $callback is null
            ? $this->applyScopes()->forceDelete()
            : $callback($this);
    }

    public async function forceDelete(): Awaitable<int> {
        // MySQL rejects index hints on single-table DELETE.
        $builder = clone $this;
        $builder->indexHint = null;
        $result = await $this->db
            ->execute(\Hacklar\Sql::raw('DELETE')->then($builder->fromWhere()));
        return $result['affected'];
    }

    private vec<(function(this): mixed)> $onCloneCallbacks = vec[];

    // Registers a callback that runs on each copy made by clone().
    public function onClone((function(this): mixed) $callback): this {
        $this->onCloneCallbacks[] = $callback;
        return $this;
    }

    <<__Override>>
    public function clone(): this {
        $copy = clone $this;
        foreach ($this->onCloneCallbacks as $callback)
            $callback($copy);
        return $copy;
    }

    public function getEagerLoads(
    ): dict<string, vec<\Hacklar\EagerLoad<TModel>>> {
        return $this->eagerLoad;
    }

    public function setEagerLoads(
        dict<string, vec<\Hacklar\EagerLoad<TModel>>> $eagerLoad,
    ): this {
        $this->eagerLoad = $eagerLoad;
        return $this;
    }

    public function withoutEagerLoad(
        \Hacklar\NamedRelation<TModel> ...$relations
    ): this {
        return $this->without(...$relations);
    }

    public function withoutEagerLoads(): this {
        $this->eagerLoad = dict[];
        return $this;
    }

    // The column name qualified with the model's table.
    public function qualifyColumn<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): string {
        return static::TABLE.'.'.$this->column($column)->name();
    }

    public function qualifyColumns(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
    ): vec<string> {
        return Vec\map($columns, $column ==> static::TABLE.'.'.$column->name());
    }

    // The single model with this key; throws when none or several match.
    public function findSole(\HackCompat\Scalar $id): Awaitable<TModel> {
        return $this->whereKey($id)->sole();
    }

    private function primaryKeyName(): string {
        invariant(
            C\count(static::PRIMARY_KEY) === 1,
            'Key lookups need a single primary key',
        );
        return static::PRIMARY_KEY[0];
    }

    public function whereKey(\HackCompat\Scalar $id): this {
        return $this->whereRaw(
            Sql::compare($this->primaryKeyName(), \Hacklar\Comparison::EQ, $id),
        );
    }

    public function orWhereKey(\HackCompat\Scalar $id): this {
        return $this->orWhereRaw(
            Sql::compare($this->primaryKeyName(), \Hacklar\Comparison::EQ, $id),
        );
    }

    public function whereKeyNot(\HackCompat\Scalar $id): this {
        return $this->whereRaw(
            Sql::compare($this->primaryKeyName(), \Hacklar\Comparison::NE, $id),
        );
    }

    public function orWhereKeyNot(\HackCompat\Scalar $id): this {
        return $this->orWhereRaw(
            Sql::compare($this->primaryKeyName(), \Hacklar\Comparison::NE, $id),
        );
    }

    public async function firstWhere<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): Awaitable<?TModel> {
        return await $this->where($key, $value, $operator)->first();
    }

    public async function firstOr(
        (function(): Awaitable<TModel>) $callback,
    ): Awaitable<TModel> {
        $model = await $this->first();
        if ($model is nonnull) return $model;
        return await $callback();
    }

    public async function valueOrFail<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<T> {
        $model = await $this->firstOrFail();
        return $this->column($column)->read($this->getModelAttributes($model));
    }

    // The models in pages of $count, ordered by the primary key unless the
    // query has an order. A callback returning false stops early, and the
    // result is then false.
    public async function chunk(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
    ): Awaitable<bool> {
        invariant($count > 0, 'Chunk size must be positive');
        $base = clone $this;
        if (C\is_empty($base->orders) && C\is_empty($base->rawOrders)) {
            foreach (static::PRIMARY_KEY as $key)
                $base->orders[$key] = \Hacklar\Direction::ASC;
        }
        $page = 1;
        do {
            $models = await (clone $base)->forPage($page, $count)->get();
            $n = C\count($models);
            if ($n === 0) break;
            if (await $callback($models, $page) === false) return false;
            $page++;
        } while ($n === $count);
        return true;
    }

    public async function chunkMap<T>(
        (function(TModel): Awaitable<T>) $callback,
        int $count = 1000,
    ): Awaitable<vec<T>> {
        $mapped = new \HH\Lib\Ref(vec[]);
        await $this->chunk($count, async ($models, $_) ==> {
            foreach ($models as $model)
                $mapped->value[] = await $callback($model);
            return true;
        });
        return $mapped->value;
    }

    public function each(
        (function(TModel, int): Awaitable<?bool>) $callback,
        int $count = 1000,
    ): Awaitable<bool> {
        return $this->chunk($count, async ($models, $_) ==> {
            foreach ($models as $index => $model) {
                if (await $callback($model, $index) === false) return false;
            }
            return true;
        });
    }

    // Streams the models, reading $chunkSize at a time.
    public async function lazy(
        int $chunkSize = 1000,
    ): AsyncGenerator<int, TModel, void> {
        invariant($chunkSize > 0, 'Chunk size must be positive');
        $base = clone $this;
        if (C\is_empty($base->orders) && C\is_empty($base->rawOrders)) {
            foreach (static::PRIMARY_KEY as $key)
                $base->orders[$key] = \Hacklar\Direction::ASC;
        }
        $page = 1;
        $index = 0;
        do {
            $models = await (clone $base)->forPage($page, $chunkSize)->get();
            foreach ($models as $model) {
                yield $index => $model;
                $index++;
            }
            $page++;
        } while (C\count($models) === $chunkSize);
    }

    // The column paged by id: the given one, or the single primary key.
    private function idColumnName<T as arraykey>(
        ?Label<TFields, \Hacklar\Column<T>> $column,
    ): string {
        return $column is null
            ? $this->primaryKeyName()
            : $this->column($column)->name();
    }

    // One page of up to $count models after (or, descending, before) the
    // last id seen, ordered by that column alone.
    private function pageAfterId(
        string $name,
        int $count,
        ?arraykey $lastId,
        bool $descending,
    ): Awaitable<vec<TModel>> {
        $page = clone $this;
        $page->orders = dict[
            $name => $descending
                ? \Hacklar\Direction::DESC
                : \Hacklar\Direction::ASC,
        ];
        $page->rawOrders = vec[];
        if ($lastId is nonnull)
            $page = $page->whereRaw(Sql::compare(
                $name,
                $descending ? \Hacklar\Comparison::LT : \Hacklar\Comparison::GT,
                $lastId,
            ));
        return $page->take($count)->get();
    }

    private function lastId(TModel $model, string $name): arraykey {
        $id = $this->getModelAttributes($model)[$name] ?? null;
        invariant($id is arraykey, 'Chunked models need an id in %s', $name);
        return $id;
    }

    // Like chunk, but each page starts after the last id of the one before,
    // so rows changed during the run are neither skipped nor repeated. The
    // column defaults to the primary key; the alias names the attribute the
    // last id is read from when it differs from the column.
    public function chunkById<T as arraykey>(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): Awaitable<bool> {
        return $this->orderedChunkById($count, $callback, $column, $alias);
    }

    public function chunkByIdDesc<T as arraykey>(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): Awaitable<bool> {
        return
            $this->orderedChunkById($count, $callback, $column, $alias, true);
    }

    public async function orderedChunkById<T as arraykey>(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
        bool $descending = false,
    ): Awaitable<bool> {
        invariant($count > 0, 'Chunk size must be positive');
        $name = $this->idColumnName($column);
        $lastId = null;
        $page = 1;
        do {
            $models =
                await $this->pageAfterId($name, $count, $lastId, $descending);
            $n = C\count($models);
            if ($n === 0) break;
            if (await $callback($models, $page) === false) return false;
            $lastId = $this->lastId($models[$n - 1], $alias ?? $name);
            $page++;
        } while ($n === $count);
        return true;
    }

    public function eachById<T as arraykey>(
        (function(TModel, int): Awaitable<?bool>) $callback,
        int $count = 1000,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): Awaitable<bool> {
        return $this->chunkById(
            $count,
            async ($models, $page) ==> {
                foreach ($models as $index => $model) {
                    $position = ($page - 1) * $count + $index;
                    if (await $callback($model, $position) === false)
                        return false;
                }
                return true;
            },
            $column,
            $alias,
        );
    }

    public function lazyById<T as arraykey>(
        int $chunkSize = 1000,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): AsyncGenerator<int, TModel, void> {
        return $this->orderedLazyById($chunkSize, $column, $alias);
    }

    public function lazyByIdDesc<T as arraykey>(
        int $chunkSize = 1000,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): AsyncGenerator<int, TModel, void> {
        return $this->orderedLazyById($chunkSize, $column, $alias, true);
    }

    protected async function orderedLazyById<T as arraykey>(
        int $chunkSize,
        ?Label<TFields, \Hacklar\Column<T>> $column,
        ?string $alias,
        bool $descending = false,
    ): AsyncGenerator<int, TModel, void> {
        invariant($chunkSize > 0, 'Chunk size must be positive');
        $name = $this->idColumnName($column);
        $lastId = null;
        $index = 0;
        do {
            $models = await $this->pageAfterId(
                $name,
                $chunkSize,
                $lastId,
                $descending,
            );
            foreach ($models as $model) {
                yield $index => $model;
                $index++;
            }
            $n = C\count($models);
            if ($n > 0)
                $lastId = $this->lastId($models[$n - 1], $alias ?? $name);
        } while ($n === $chunkSize);
    }

    // Streams every model of one query.
    public async function cursor(): AsyncGenerator<int, TModel, void> {
        foreach (await $this->get() as $index => $model)
            yield $index => $model;
    }

    private function step<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        num $amount,
        \Hacklar\Sql $operator,
    ): Awaitable<int> {
        return $this->stepEach(
            vec[tuple($this->column($key)->name(), $amount)],
            $operator,
        );
    }

    private async function stepEach(
        vec<(string, num)> $steps,
        \Hacklar\Sql $operator,
    ): Awaitable<int> {
        invariant(!C\is_empty($steps), 'Nothing to increment');
        $assignments = vec[];
        foreach ($steps as list($name, $amount)) {
            invariant(
                C\contains(static::UPDATE_FIELDS, $name) &&
                    !C\contains_key(static::ENCRYPTED, $name),
                'Only writable unencrypted columns can be incremented',
            );
            $field = Sql::identifier($name);
            $assignments[] = $field->then(Sql::raw(' = '))
                ->then($field)
                ->then($operator)
                ->then(Sql::value(\Hacklar\Value::scalar($amount)));
        }
        $builder = $this->applyScopes();
        $set = Sql::join($assignments, Sql::raw(', '));
        $touched = $builder->addUpdatedAtColumn(dict[]);
        if (!C\is_empty($touched))
            $set = $set->then(Sql::raw(', '))
                ->then(\Hacklar\Writes::assignments($touched));
        $result = await $this->db->execute(
            Sql::raw('UPDATE ')->then(Sql::identifier(static::TABLE))
                ->then(Sql::raw(' SET '))
                ->then($set)
                ->then(Sql::raw(' WHERE '))
                ->then($builder->writePredicate()),
        );
        return $result['affected'];
    }

    // Several numeric columns in one UPDATE, given as enum class members
    // with their amounts: vec[tuple(UsersFields::score, 2)].
    public function incrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
    ): Awaitable<int> {
        return $this->stepEach(
            Vec\map($columns, $c ==> tuple($c[0]->name(), $c[1])),
            Sql::raw(' + '),
        );
    }

    public function decrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
    ): Awaitable<int> {
        return $this->stepEach(
            Vec\map($columns, $c ==> tuple($c[0]->name(), $c[1])),
            Sql::raw(' - '),
        );
    }

    // Every column the table's rows are read with.
    public function getColumns(): vec<string> {
        return static::FIELDS;
    }

    public function increment<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
    ): Awaitable<int> {
        return $this->step($column, $amount, Sql::raw(' + '));
    }

    public function decrement<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
    ): Awaitable<int> {
        return $this->step($column, $amount, Sql::raw(' - '));
    }
}
