namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Str, Vec};

use type HH\EnumClass\Label;
use type HH\MemberOf;
use type Illuminate\Database\MultipleRecordsFoundException;
use type Illuminate\Database\Query\Builder as QueryBuilder;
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

abstract class Builder<TFields, TModel> {
    abstract const string TABLE;
    abstract const vec<string> FIELDS;
    abstract const vec<string> PRIMARY_KEY;
    const vec<string> UPDATE_FIELDS = vec[];
    const dict<string, string> ENCRYPTED = dict[];
    abstract protected function column<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Column<T>;
    abstract protected function newModelFromBuilder(
        \Hacklar\RawRow $row,
    ): Awaitable<TModel>;
    protected function newModelFromBuilderWithAggregates(
        \Hacklar\RawRow $_row,
        RelationAggregateValues $_aggregates,
    ): Awaitable<TModel> {
        throw new \LogicException(
            'The query builder must implement relationship aggregate hydration',
        );
    }
    abstract public function getModel(): TModel;
    abstract protected function getDefaultPerPage(): int;
    abstract protected function getModelAttributes(
        TModel $model,
    ): \Hacklar\RawRow;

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
    private vec<\Hacklar\Sql> $clauses = vec[];
    private ?OneOfManyConstraint $oneOfMany = null;
    private dict<string, \Hacklar\Direction> $orders = dict[];
    private dict<string, \Hacklar\Sql> $orderExpressions = dict[];
    private ?int $take = null;
    private ?int $skip = null;
    private bool $locking = false;

    private bool $useWritePdo = false;

    public function __construct(protected \Hacklar\Executor $db) {}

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

    public function withMin<
        TRelatedFields,
        TRelated,
        TResult,
        T as \Hacklar\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $field,
    ): this {
        return $this->withAggregate($relation->min($field));
    }

    public function withMax<
        TRelatedFields,
        TRelated,
        TResult,
        T as \Hacklar\Scalar,
    >(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $field,
    ): this {
        return $this->withAggregate($relation->max($field));
    }

    public function withSum<TRelatedFields, TRelated, TResult, T as ?num>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $field,
    ): this {
        return $this->withAggregate($relation->sum($field));
    }

    public function withAvg<TRelatedFields, TRelated, TResult, T as ?num>(
        AggregateRelationLabel<TModel, TRelatedFields, TRelated, TResult>
            $relation,
        MemberOf<TRelatedFields, \Hacklar\Column<T>> $field,
    ): this {
        return $this->withAggregate($relation->avg($field));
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

    public function hasNamedScope(string $name): bool {
        $model = $this->getModel();
        return $model is Model<_, _, _, _> && $model->hasNamedScope($name);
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

    public function callScope((function(this): mixed) $scope): this {
        $whereCount = C\count($this->clauses);
        $scope($this);

        $added = Vec\drop($this->clauses, $whereCount);
        if (C\is_empty($added)) return $this;

        $this->clauses = Vec\take($this->clauses, $whereCount);
        return $this->condition(\Hacklar\Sql::allOf($added)->parens());
    }

    public function applyScopes(): this {
        if ($this->applyingScopes || C\is_empty($this->scopes)) return $this;
        $builder = clone $this;
        $builder->applyingScopes = true;
        $whereCount = C\count($builder->clauses);
        foreach ($this->scopes as $identifier => $scope) {
            if (!C\contains_key($builder->scopes, $identifier)) continue;
            if ($scope is Scope<_, _>) {
                $scope->apply($builder, $this->getModel());
            } else {
                $scope($builder);
            }
        }
        // Global scopes constrain the candidates before the winner is selected.
        $winner = $builder->oneOfMany;
        if ($winner is nonnull) {
            $added = Vec\drop($builder->clauses, $whereCount);
            if (!C\is_empty($added)) {
                $winner['predicates'][] = \Hacklar\Sql::allOf($added)->parens();
                $builder->oneOfMany = $winner;
                $builder->clauses = Vec\take($builder->clauses, $whereCount);
            }
        }
        // The clone already contains these conditions.
        $builder->scopes = dict[];
        $builder->applyingScopes = false;
        return $builder;
    }

    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $db = $this->db;
        return $db is \Hacklar\SavepointExecutor
            ? $db->withSavepointIfNeeded($work)
            : $work();
    }

    public function useWritePdo(): this {
        $this->useWritePdo = true;
        return $this;
    }

    private function read(\Hacklar\Sql $sql): Awaitable<\Hacklar\QueryResult> {
        return \Hacklar\ReadWriteConnection::read(
            $this->db,
            $sql,
            $this->useWritePdo,
        );
    }

    private function condition(\Hacklar\Sql $clause): this {
        $next = $this;
        $next->clauses[] = $clause;
        return $next;
    }

    public function where<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            \Hacklar\Sql::compare(
                $this->column($key)->name(),
                $operator,
                $value,
            ),
        );
    }

    public function whereRaw(\Hacklar\Sql $sql): this {
        return $this->condition($sql);
    }

    public function whereBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        invariant(
            $low is nonnull && $high is nonnull,
            'BETWEEN needs two bounds',
        );
        return $this->condition(
            \Hacklar\Sql::between($this->column($key)->name(), $low, $high),
        );
    }

    public function whereLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $pattern,
    ): this {
        return $this->condition(
            \Hacklar\Sql::like($this->column($key)->name(), $pattern),
        );
    }

    private function document<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Sql {
        return \Illuminate\Database\Query\Builder::column(
            static::TABLE,
            $this->column($key)->name(),
        );
    }

    public function whereJsonEq<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        \Hacklar\JsonScalar $expected,
    ): this {
        return $this->condition(\Hacklar\JsonQuery::eq(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $expected,
        ));
    }

    public function whereJsonIn<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        $document = $this->document($key);
        $dialect = $this->db->dialect();
        return $this->condition(\Hacklar\Sql::anyOf(
            \HH\Lib\Vec\map(
                $values,
                $value ==>
                    \Hacklar\JsonQuery::eq($dialect, $document, $path, $value),
            ),
        ));
    }

    public function whereJsonHasKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        bool $present = true,
    ): this {
        return $this->condition(\Hacklar\JsonQuery::hasKey(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $present,
        ));
    }

    public function whereJsonContains<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $present = true,
    ): this {
        return $this->condition(\Hacklar\JsonQuery::contains(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $values,
            $present,
        ));
    }

    public function whereJsonLength<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        \Hacklar\Comparison $comparison,
        int $length,
    ): this {
        return $this->condition(\Hacklar\JsonQuery::length(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $comparison,
            $length,
        ));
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

    protected function searchColumns(
        vec<string> $columns,
        string $terms,
    ): this {
        $query = $this;
        foreach (Str\split(Str\trim($terms), ' ') as $term) {
            if ($term === '') continue;
            $escaped = Str\replace(
                Str\replace(Str\replace($term, '!', '!!'), '%', '!%'),
                '_',
                '!_',
            );
            $matches = vec[];
            foreach ($columns as $column) {
                $matches[] = \Hacklar\Sql::like($column, '%'.$escaped.'%')
                    ->then(\Hacklar\Sql::raw(' ESCAPE '))
                    ->then(\Hacklar\Sql::value('!'));
            }
            $query = $query->condition(\Hacklar\Sql::anyOf($matches));
        }
        return $query;
    }

    public function whereIn<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<T> $values,
    ): this {
        return $this->condition(
            \Hacklar\Sql::inList($this->column($key)->name(), $values),
        );
    }

    public function whereInQuery<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Illuminate\Database\Query\Builder $query,
    ): this {
        return $this->whereInSubquery($key, $query->toSql());
    }

    protected function whereInSubquery<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Sql $query,
    ): this {
        return $this->condition(
            \Hacklar\Sql::identifier($this->column($key)->name())
                ->then(\Hacklar\Sql::raw(' IN '))
                ->then($query->parens()),
        );
    }

    public function relatedKeys<T as \Hacklar\Scalar>(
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

    public function anyOf((function(this): this) $group): this {
        return $this->condition(\Hacklar\Sql::anyOf($this->grouped($group)));
    }

    protected function allOf((function(this): this) $group): this {
        return $this->condition(\Hacklar\Sql::allOf($this->grouped($group)));
    }

    protected function negate((function(this): this) $group): this {
        return $this->condition(
            \Hacklar\Sql::raw('NOT COALESCE(')
                ->then(\Hacklar\Sql::allOf($this->grouped($group)))
                ->then(\Hacklar\Sql::raw(', 0)')),
        );
    }

    private function grouped((function(this): this) $group): vec<\Hacklar\Sql> {
        $empty = clone $this;
        $empty->clauses = vec[];
        return $group($empty)->clauses;
    }

    public function orderBy<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Direction $direction = \Hacklar\Direction::ASC,
    ): this {
        $next = $this;
        $name = $this->column($key)->name();
        $next->orders[$name] = $direction;
        return $next;
    }

    public function orderByJson<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        \Hacklar\Direction $direction = \Hacklar\Direction::ASC,
    ): this {
        $next = $this;
        $name =
            $this->column($key)->name().'->'.(\json_encode($path) as string);
        $next->orders[$name] = $direction;
        $next->orderExpressions[$name] =
            \Hacklar\JsonQuery::scalar($this->document($key), $path);
        return $next;
    }

    protected function pageBy<T as arraykey>(
        Label<TFields, \Hacklar\Column<T>> $key,
        ?T $cursor,
        int $size,
    ): this {
        invariant($size > 0, 'Page size must be positive');
        $page = clone $this;
        $page->orders = dict[];
        $page->orderExpressions = dict[];
        $page = $page->orderBy($key)->limit($size);
        return $cursor is null
            ? $page
            : $page->where($key, $cursor, \Hacklar\Comparison::GT);
    }

    public function limit(int $limit, int $offset = 0): this {
        invariant($limit >= 0 && $offset >= 0, 'Negative limit or offset');
        $next = $this;
        $next->take = $limit;
        $next->skip = $offset;
        return $next;
    }

    public function lockForUpdate(): this {
        invariant(
            $this->db is \Hacklar\Transaction &&
                $this->db->dialect() === \Hacklar\Dialect::MYSQL,
            'FOR UPDATE requires a MySQL transaction',
        );
        $next = $this;
        $next->locking = $this->db->dialect() === \Hacklar\Dialect::MYSQL;
        return $next;
    }

    public function whereOneOfMany<
        TGroup as ?arraykey,
        TValue as \Hacklar\Scalar,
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

    private function predicate(): \Hacklar\Sql {
        $predicate = \Hacklar\Sql::allOf($this->clauses);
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
        return C\is_empty($this->clauses)
            ? $matches
            : \Hacklar\Sql::allOf(vec[$matches, $predicate->parens()]);
    }

    private function fromWhere(): \Hacklar\Sql {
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
            ->then(\Hacklar\Sql::allOf($this->clauses));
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

    private function fromPredicate(\Hacklar\Sql $predicate): \Hacklar\Sql {
        return \Hacklar\Sql::raw(' FROM ')
            ->then(\Hacklar\Sql::identifier(static::TABLE))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then($predicate);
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
        $match = QueryBuilder::column($related, $relatedKey);
        $filters = vec[];
        if ($join is nonnull) {
            $from = $from->then(Sql::raw(' INNER JOIN '))
                ->then(Sql::identifier($join['table']))
                ->then(Sql::raw(' AS '))
                ->then(Sql::identifier($pivot))
                ->then(Sql::raw(' ON '))
                ->then($match)
                ->then(Sql::raw(' = '))
                ->then(QueryBuilder::column($pivot, $join['foreign']));
            $match = QueryBuilder::column($pivot, $join['local']);
            $discriminator = $join['discriminator'] ?? null;
            if ($discriminator is nonnull) {
                list($column, $value) = $discriminator;
                $filters[] = QueryBuilder::column($pivot, $column)
                    ->then(Sql::raw(' = '))
                    ->then(Sql::value($value));
            }
        }
        $filters[] = $match->then(Sql::raw(' = '))
            ->then(QueryBuilder::column($parentTable, $parentKey));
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
                : QueryBuilder::column($related, $field);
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

    private function select(\Hacklar\Sql $columns): \Hacklar\Sql {
        $sql = \Hacklar\Sql::raw('SELECT ')->then($columns)
            ->then($this->fromWhere());
        if (!C\is_empty($this->orders)) {
            $sql = $sql->then(\Hacklar\Sql::raw(' ORDER BY '))
                ->then($this->orderSql());
        }
        if ($this->take is nonnull)
            $sql = $sql->then(\Hacklar\Sql::raw(' LIMIT '))
                ->then(\Hacklar\Sql::value($this->take));
        if ($this->skip is nonnull && $this->skip > 0)
            $sql = $sql->then(\Hacklar\Sql::raw(' OFFSET '))
                ->then(\Hacklar\Sql::value($this->skip));
        if ($this->locking) $sql = $sql->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        return $sql;
    }

    private function orderSql(): \Hacklar\Sql {
        $orders = vec[];
        foreach ($this->orders as $column => $direction)
            $orders[] = (
                $this->orderExpressions[$column] ??
                \Hacklar\Sql::identifier($column)
            )->then(
                $direction === \Hacklar\Direction::ASC
                    ? \Hacklar\Sql::raw(' ASC')
                    : \Hacklar\Sql::raw(' DESC'),
            );
        return \Hacklar\Sql::join($orders, \Hacklar\Sql::raw(', '));
    }

    protected async function selectFields(
        vec<string> $names,
    ): Awaitable<vec<\Hacklar\RawRow>> {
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
        vec<\Hacklar\RawRow> $items,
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
        $offset = \Hacklar\Pagination::offset($page, $perPage);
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
                \Hacklar\Pagination::offset($page, $perPage),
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
            $cursor = Cursor::fromEncoded($cursor) ??
                \Hacklar\Pagination::legacyCursor($cursor, $builder->orders);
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

    public async function count(): Awaitable<int> {
        $builder = $this->applyScopes();
        $r = await $builder->read(
            \Hacklar\Sql::raw('SELECT COUNT(*) AS n')->then(
                $builder->fromWhere(),
            ),
        );
        return \Hacklar\Value::integer($r['rows'][0]['n'] ?? null);
    }

    public async function countDistinct<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<int> {
        $field = \Hacklar\Sql::identifier($this->column($key)->name());
        $value = await $this->aggregate(
            \Hacklar\Sql::raw('COUNT(DISTINCT ')->then($field)
                ->then(\Hacklar\Sql::raw(')')),
        );
        return \Hacklar\Value::integer($value);
    }

    public async function exists(): Awaitable<bool> {
        $builder = $this->applyScopes();
        if ($builder->take === 0) return false;
        $result = await $builder->read(
            $builder->limit(1, $builder->skip ?? 0)
                ->select(\Hacklar\Sql::raw('1')),
        );
        return !C\is_empty($result['rows']);
    }

    public async function sum<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<num> {
        $value = await $this->aggregate(
            $this->aggregateField($key, \Hacklar\Sql::raw('SUM')),
        );
        return $value is null ? 0 : \Hacklar\Value::number($value);
    }

    public async function average<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<?float> {
        $value = await $this->aggregate(
            $this->aggregateField($key, \Hacklar\Sql::raw('AVG')),
        );
        return $value is null ? null : \Hacklar\Value::decimalFloat($value);
    }

    public function min<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<?T> {
        return $this->extreme($key, \Hacklar\Sql::raw('MIN'));
    }

    public function max<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<?T> {
        return $this->extreme($key, \Hacklar\Sql::raw('MAX'));
    }

    private async function extreme<T as \Hacklar\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Sql $function,
    ): Awaitable<?T> {
        $value = await $this->aggregate($this->aggregateField($key, $function));
        if ($value is null) return null;
        $column = $this->column($key);
        return $column->read(dict[$column->name() => $value]);
    }

    private function aggregateField<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Sql $function,
    ): \Hacklar\Sql {
        return $function->then(
            \Hacklar\Sql::identifier($this->column($key)->name())->parens(),
        );
    }

    private async function aggregate(
        \Hacklar\Sql $expression,
    ): Awaitable<mixed> {
        $builder = $this->applyScopes();
        $result = await $builder->read(
            \Hacklar\Sql::raw('SELECT ')->then($expression)
                ->then(\Hacklar\Sql::raw(' AS stat_value'))
                ->then($builder->fromWhere()),
        );
        return $result['rows'][0]['stat_value'] ?? null;
    }

    public static function emptyStats(): \Hacklar\NumericStats {
        return shape(
            'count' => 0,
            'count_values' => 0,
            'sum' => 0,
            'average' => null,
            'min' => null,
            'max' => null,
        );
    }

    public async function numericStats<TGroup as ?arraykey, T as ?num>(
        Label<TFields, \Hacklar\Column<TGroup>> $groupKey,
        Label<TFields, \Hacklar\Column<T>> $valueKey,
    ): Awaitable<dict<arraykey, \Hacklar\NumericStats>> {
        $group = $this->column($groupKey);
        $groupField = \Hacklar\Sql::identifier($group->name());
        $valueField = \Hacklar\Sql::identifier($this->column($valueKey)->name())
            ->parens();
        $projection = \Hacklar\Sql::join(
            vec[
                $groupField->then(\Hacklar\Sql::raw(' AS lara_group')),
                \Hacklar\Sql::raw('COUNT(*) AS lara_count'),
                \Hacklar\Sql::raw('COUNT')->then($valueField)
                    ->then(\Hacklar\Sql::raw(' AS lara_count_values')),
                \Hacklar\Sql::raw('SUM')->then($valueField)
                    ->then(\Hacklar\Sql::raw(' AS lara_sum')),
                \Hacklar\Sql::raw('AVG')->then($valueField)
                    ->then(\Hacklar\Sql::raw(' AS lara_avg')),
                \Hacklar\Sql::raw('MIN')->then($valueField)
                    ->then(\Hacklar\Sql::raw(' AS lara_min')),
                \Hacklar\Sql::raw('MAX')->then($valueField)
                    ->then(\Hacklar\Sql::raw(' AS lara_max')),
            ],
            \Hacklar\Sql::raw(', '),
        );
        $builder = $this->applyScopes();
        $sql = \Hacklar\Sql::raw('SELECT ')->then($projection)
            ->then($builder->fromWhere())
            ->then(\Hacklar\Sql::raw(' GROUP BY '))
            ->then($groupField);
        $result = await $builder->read($sql);
        $stats = dict[];
        foreach ($result['rows'] as $row) {
            $key = $group->read(
                dict[$group->name() => $row['lara_group'] ?? null],
            );
            if ($key is null) continue;
            $average = $row['lara_avg'] ?? null;
            $minimum = $row['lara_min'] ?? null;
            $maximum = $row['lara_max'] ?? null;
            $stats[$key] = shape(
                'count' => \Hacklar\Value::integer($row['lara_count'] ?? null),
                'count_values' =>
                    \Hacklar\Value::integer($row['lara_count_values'] ?? null),
                'sum' => \Hacklar\Value::number($row['lara_sum'] ?? 0),
                'average' => $average is null
                    ? null
                    : \Hacklar\Value::decimalFloat($average),
                'min' =>
                    $minimum is null ? null : \Hacklar\Value::number($minimum),
                'max' =>
                    $maximum is null ? null : \Hacklar\Value::number($maximum),
            );
        }
        return $stats;
    }

    public async function pluck<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<vec<T>> {
        $column = $this->column($key);
        $builder = $this->applyScopes();
        $result = await $builder->read(
            $builder->select(\Hacklar\Sql::identifier($column->name())),
        );
        $values = vec[];
        foreach ($result['rows'] as $row)
            $values[] = $column->read($row);
        return $values;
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
        dict<string, \Hacklar\Scalar> $values,
    ): dict<string, \Hacklar\Scalar> {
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
        dict<string, \Hacklar\Scalar> $values,
    ): Awaitable<int> {
        $builder = $this->applyScopes();
        return
            await $builder->writeFields($builder->addUpdatedAtColumn($values));
    }

    public async function compareAndUpdateColumn<T as \Hacklar\Scalar>(
        MemberOf<TFields, \Hacklar\Column<T>> $column,
        string $identifier,
        string $expected,
        T $replacement,
    ): Awaitable<?dict<string, \Hacklar\Scalar>> {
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
        dict<string, \Hacklar\Scalar> $values,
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
        $result = await $this->db
            ->execute(\Hacklar\Sql::raw('DELETE')->then($this->fromWhere()));
        return $result['affected'];
    }
}
