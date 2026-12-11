namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Dict, Str, Vec};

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
    'partition' => \Hacklar\Sql,
    'order' => \Hacklar\Sql,
    'predicates' => vec<\Hacklar\Sql>,
    'winnerPredicate' => \Hacklar\Sql,
);

case type AfterQueryResult<TModel> = ?vec<TModel> | Awaitable<?vec<TModel>>;
type AfterQueryCallback<TModel> = (function(
    vec<TModel>,
): AfterQueryResult<TModel>);

abstract class Builder<TFields, TModel, TRelations>
    extends \Illuminate\Database\Query\Builder<TFields>
    implements \Illuminate\Contracts\Database\Eloquent\Builder {
    use Concerns\QueriesRelationships<TFields, TModel, TRelations>;
    use \Illuminate\Database\Concerns\BuildsQueries<TFields, TModel>;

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
    private dict<string, GlobalScope<TFields, TModel, TRelations>> $scopes =
        dict[];
    private vec<string> $removedScopes = vec[];
    private bool $applyingScopes = false;
    private dict<string, QueryMacroHandler<TFields, TModel, TRelations>>
        $localMacros = dict[];
    private vec<AfterQueryCallback<TModel>> $afterQueryCallbacks = vec[];
    private ?(function(Builder<TFields, TModel, TRelations>): Awaitable<int>)
        $onDelete = null;
    private ?OneOfManyConstraint $oneOfMany = null;
    private dict<string, \HackCompat\Scalar> $pendingAttributes = dict[];
    private dict<string, string> $pendingCasts = dict[];

    // The relation a label of the model's relations enum names, as
    // column() resolves a column label; generated queries implement it.
    abstract public function relation<T>(Label<TRelations, T> $label): T;

    public function with(
        Label<TRelations, \Hacklar\EagerLoad<TModel>> ...$relations
    ): this {
        return $this->withEager(
            ...\HH\Lib\Vec\map($relations, $label ==> $this->relation($label))
        );
    }

    /**
     * with() for composed eager loads that no label names: nested
     * (Laravel's 'posts.comments'), constrained (Laravel's
     * ['posts' => fn($query) => ...]) and morph loads, built from the
     * resolved relation, as in Users::relation(#posts)->with(...).
     */
    public function withEager(\Hacklar\EagerLoad<TModel> ...$relations): this {
        foreach ($relations as $relation) {
            $name = $relation->name();
            $this->eagerLoad[$name] ??= vec[];
            $this->eagerLoad[$name][] = $relation;
        }
        return $this;
    }

    public function without(
        Label<TRelations, \Hacklar\NamedRelation<TModel>> ...$relations
    ): this {
        foreach ($relations as $relation)
            unset($this->eagerLoad[$this->relation($relation)->name()]);
        return $this;
    }

    public function withOnly(
        Label<TRelations, \Hacklar\EagerLoad<TModel>> ...$relations
    ): this {
        $this->eagerLoad = dict[];
        return $this->with(...$relations);
    }

    // Laravel's withAttributes: a column value for the models this query
    // makes (newModelInstance(), make(), create() and the firstOr*
    // helpers), and with $asConditions a where clause on it. Laravel takes
    // an array or a name and value; here each call takes one column label
    // and its typed value. The value is stored as the column writes it,
    // without the model's attribute mutators, and attributes given to the
    // maker take precedence.
    public function withAttributes<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $attributes,
        T $value,
        bool $asConditions = true,
    ): this {
        if ($asConditions) $this->where($attributes, $value);
        $definition = $this->column($attributes);
        $this->pendingAttributes[$definition->name()] =
            $definition->write($value);
        return $this;
    }

    // The column values withAttributes() gives the models this query makes.
    public function getPendingAttributes(): dict<string, \HackCompat\Scalar> {
        return $this->pendingAttributes;
    }

    // Laravel's withCasts: casts merged into the models this query
    // retrieves or makes, as Model::mergeCasts() takes them.
    public function withCasts(dict<string, string> $casts): this {
        $this->pendingCasts = Dict\merge($this->pendingCasts, $casts);
        return $this;
    }

    // Applies withAttributes() and withCasts() to a new model; generated
    // queries' newModelInstance() calls it with the attribute names given.
    protected function applyPendingAttributes(
        TModel $model,
        keyset<string> $given,
    ): TModel {
        if (!$model is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>)
            return $model;
        if (!C\is_empty($this->pendingCasts))
            $model->mergeCasts($this->pendingCasts);
        $pending = Dict\filter_keys(
            $this->pendingAttributes,
            $name ==> !C\contains($given, $name),
        );
        if (!C\is_empty($pending))
            $model->setRawAttributes(
                Dict\merge($pending, $model->getAttributes()),
            );
        return $model;
    }

    // Moves the query's limit to a per-group limit on the column, as
    // Laravel's to-many relations turn limit() into groupLimit() while
    // eager loading; generated eager loaders call it on a constrained query.
    public function limitPerGroup<T>(
        Label<TFields, \Hacklar\Column<T>> $partition,
    ): this {
        $limit = $this->take;
        if ($limit is null) return $this;
        $this->take = null;
        return $this->groupLimit($limit, $partition);
    }

    // Laravel's setModel: the model this query hydrates from and makes.
    // The table is the generated query's, so unlike Laravel it does not
    // change the FROM clause.
    abstract public function setModel(TModel $model): this;

    // Laravel's getRelation: the relation the callback returns for a new
    // model, built without its single-parent constraints, as eager loading
    // builds it. Laravel takes the relation's method name.
    public function getRelation<TRelation>(
        (function(TModel): TRelation) $name,
    ): TRelation {
        return Relations\Relation::noConstraintsForRelation(
            () ==> $name($this->newModelInstance()),
        );
    }

    public function withGlobalScope(
        string $identifier,
        GlobalScope<TFields, TModel, TRelations> $scope,
    ): this {
        $this->scopes[$identifier] = $scope;
        if ($scope is ScopeExtension<_, _, _>) {
            $scope->extend(
                $this,
                ($builder, $columns) ==> $builder->updateFields($columns),
            );
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Builder macro registration is fluent. */
    public function macro<TArguments, TResult>(
        QueryMacro<TFields, TModel, TRelations, TArguments, TResult> $macro,
        (function(
            Builder<TFields, TModel, TRelations>,
            TArguments,
        ): Awaitable<TResult>) $callback,
    ): this {
        invariant($macro->name() !== '', 'A query macro requires a name');
        $this->localMacros[$macro->name()] = $macro->handler($callback);
        return $this;
    }

    public function getMacro(
        string $name,
    ): ?QueryMacroHandler<TFields, TModel, TRelations> {
        return $this->localMacros[$name] ?? null;
    }

    public function hasMacro(string $name): bool {
        return C\contains_key($this->localMacros, $name);
    }

    public async function callMacro<TArguments, TResult>(
        QueryMacro<TFields, TModel, TRelations, TArguments, TResult> $macro,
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
        GlobalScopeKey<TFields, TModel, TRelations> $scope,
    ): this {
        $identifier = $scope is string ? $scope : \get_class($scope);
        unset($this->scopes[$identifier]);
        $this->removedScopes[] = $identifier;
        return $this;
    }

    public function withoutGlobalScopes(
        ?vec<GlobalScopeKey<TFields, TModel, TRelations>> $scopes = null,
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
        return $model is Model<_, _, _, _, _> && $model->hasNamedScope($scope);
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
    // A scope that opens with orWhere() joins the query with OR, as
    // Laravel keeps the first clause's boolean.
    public function callScope((function(this): mixed) $scope): this {
        $original = $this->conditions();
        $this->setConditions(vec[]);
        $scope($this);
        $opened = $this->openedWithOr;
        $added = $this->conditions();
        $this->setConditions($original);
        if (C\is_empty($added)) return $this;
        $group = \Hacklar\Sql::allOf($added)->parens();
        return $opened ? $this->alternative($group) : $this->condition($group);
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
        // Each scope's clauses are grouped on their own, as Laravel's
        // callScope nests them, so an OR inside one scope does not swallow
        // the next scope's clauses.
        $added = vec[];
        foreach ($self->scopes as $identifier => $scope) {
            if (!C\contains_key($builder->scopes, $identifier)) continue;
            $builder->setConditions(vec[]);
            if ($scope is Scope<_, _, _>) {
                $scope->apply($builder, $self->getModel());
            } else {
                $scope($builder);
            }
            $clauses = $builder->conditions();
            if (C\count($clauses) === 1) {
                $added[] = $clauses[0];
            } else if (!C\is_empty($clauses)) {
                $added[] = \Hacklar\Sql::allOf($clauses)->parens();
            }
        }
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
        $result = await $builder->read($builder->selectSql($projection));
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
        $selected = $builder->selectSql(
            $builder->columnSql($this->column($key)->name()),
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

    // Ranks the rows within each value of $partition, an expression over
    // this table's row (a through relation's intermediate key subquery),
    // and keeps the best row of each.
    public function whereOneOfManyPartition<TValue as \HackCompat\Scalar>(
        Sql $partition,
        ?Label<TFields, \Hacklar\Column<TValue>> $rank,
        \Hacklar\Direction $direction,
        ?\Hacklar\Direction $tieDirection = null,
    ): this {
        return $this->constrainOneOfManyBy(
            $partition,
            vec[],
            $rank is null
                ? dict[]
                : dict[$this->column($rank)->name() => $direction],
            $rank is null ? $direction : ($tieDirection ?? $direction),
        );
    }

    private function constrainOneOfMany<TGroup as ?arraykey>(
        \Hacklar\Column<TGroup> $group,
        ?vec<TGroup> $keys,
        dict<string, \Hacklar\Direction> $directions,
        \Hacklar\Direction $tieDirection,
        ?Sql $candidateConstraint,
    ): this {
        $partition = $group->name();
        $predicates =
            $keys is null ? vec[] : vec[Sql::inList($partition, $keys)];
        if ($candidateConstraint is nonnull)
            $predicates[] = $candidateConstraint;
        return $this->constrainOneOfManyBy(
            \Hacklar\Sql::identifier($partition),
            $predicates,
            $directions,
            $tieDirection,
        );
    }

    private function constrainOneOfManyBy(
        Sql $partition,
        vec<Sql> $predicates,
        dict<string, \Hacklar\Direction> $directions,
        \Hacklar\Direction $tieDirection,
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
            $winner['partition'],
            $winner['order'],
            $this->fromPredicate(\Hacklar\Sql::allOf($winner['predicates'])),
            $winner['winnerPredicate'],
        );
    }

    // $fieldOnPivot: whether $field is a column of the pivot or through
    // table, as in Laravel's withSum('relation', 'pivot_table.column').
    public function relationAggregateSql(
        RelationAggregateFunction $function,
        ?string $field,
        string $parentTable,
        string $parentKey,
        string $relatedKey,
        ?RelationAggregateJoin $join,
        bool $fieldOnPivot = false,
    ): Sql {
        invariant(
            !$fieldOnPivot || ($field is nonnull && $join is nonnull),
            'A pivot aggregate needs a pivot column and a relation with a pivot',
        );
        if ($field is nonnull && !$fieldOnPivot) {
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
        if ($field is nonnull && $field !== $relatedKey && !$fieldOnPivot)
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
            $deletedAt = $join['deleted_at'] ?? null;
            if ($deletedAt is nonnull)
                $filters[] = \Hacklar\Sql::column($pivot, $deletedAt)
                    ->then(Sql::raw(' IS NULL'));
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
                : \Hacklar\Sql::column(
                    $fieldOnPivot ? $pivot : $related,
                    $field,
                );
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
        $builder = $this->applyScopes();
        foreach ($names as $name)
            $fields[] = $builder->columnSql($name);
        $result = await $builder->read(
            $builder->selectSql(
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
        $columns = vec[$this->projection()];
        foreach ($this->aggregateProjections as $projection)
            $columns[] = $projection->toSql($this->db, static::TABLE);
        return Sql::join($columns, Sql::raw(', '));
    }

    private function selectModel(): Sql {
        return $this->selectSql($this->projectedModelColumns());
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
            $model = await (
                C\is_empty($aggregates)
                    ? $this->newModelFromBuilder($item)
                    : $this->newModelFromBuilderWithAggregates(
                        $item,
                        $aggregates,
                    )
            );
            if (
                !C\is_empty($this->pendingCasts) &&
                $model is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>
            )
                $model->mergeCasts($this->pendingCasts);
            $models[] = $model;
        }
        if (
            C\count($models) > 1 &&
            \Illuminate\Database\Eloquent\Model::preventsLazyLoading()
        ) {
            foreach ($models as $model) {
                if (
                    $model is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>
                )
                    $model->preventsLazyLoading = true;
            }
        }
        if (
            \Illuminate\Database\Eloquent\Model::isAutomaticallyEagerLoadingRelationships()
        ) {
            $autoloading = vec[];
            foreach ($models as $model) {
                if ($model is \HackCompat\Database\EloquentModel)
                    $autoloading[] = $model;
            }
            (new \Illuminate\Database\Eloquent\Collection($autoloading))
                ->withRelationshipAutoloading();
        }
        return $models;
    }

    // Laravel's fromQuery: models hydrated from a raw select.
    public async function fromQuery(Sql $query): Awaitable<vec<TModel>> {
        $result = await $this->read($query);
        return await $this->hydrate($result['rows']);
    }

    /*
     * Laravel's creation helpers take attribute arrays. Here they take the
     * query's typed insert and update rows; generated queries override make,
     * firstOrNew, firstOrCreate, updateOrCreate, update and upsert with their
     * own shapes, and a model without insertable or updatable rows has
     * uninhabited row types, so these defaults cannot be reached for it.
     */
    public function make(this::TInsert $attributes): TModel {
        throw new \LogicException(
            \get_class($this).' has no typed rows for this method',
        );
    }

    public async function create(this::TInsert $attributes): Awaitable<TModel> {
        $model = $this->make($attributes);
        invariant($model is Model<_, _, _, _, _>, 'Expected an Eloquent model');
        await $model->save();
        return $model;
    }

    public function createQuietly(
        this::TInsert $attributes,
    ): Awaitable<TModel> {
        return Model::withoutEvents(() ==> $this->create($attributes));
    }

    public function forceCreate(this::TInsert $attributes): Awaitable<TModel> {
        return Model::unguarded(() ==> $this->create($attributes));
    }

    public function forceCreateQuietly(
        this::TInsert $attributes,
    ): Awaitable<TModel> {
        return Model::withoutEvents(() ==> $this->forceCreate($attributes));
    }

    // Laravel's createOrFirst: insert the row with the values merged in,
    // and on a unique constraint violation read the row matching the
    // attributes alone from the writer.
    public async function createOrFirst(
        this::TInsert $attributes,
        ?this::TUpdate $values = null,
    ): Awaitable<TModel> {
        $model = $this->makeWith($attributes, $values);
        try {
            return await $this->withSavepointIfNeeded(
                () ==> self::saveNewModel($model),
            );
        } catch (\Illuminate\Database\UniqueConstraintViolationException $e) {
            $model = await $this->useWritePdo()->firstOrNew($attributes);
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected an Eloquent model',
            );
            if (!$model->exists) throw $e;
            return $model;
        }
    }

    private static async function saveNewModel(
        TModel $model,
    ): Awaitable<TModel> {
        $saving = $model;
        invariant(
            $saving is Model<_, _, _, _, _>,
            'Expected an Eloquent model',
        );
        await $saving->save();
        return $model;
    }

    /*
     * make(array_merge($attributes, $values)) in Laravel, which the
     * creation helpers use: a new model from the typed insert row with the
     * typed values filled over it. Generated queries override it.
     */
    public function makeWith(
        this::TInsert $attributes,
        ?this::TUpdate $values = null,
    ): TModel {
        if ($values is nonnull)
            throw new \LogicException(
                \get_class($this).' has no typed rows for this method',
            );
        return $this->make($attributes);
    }

    public function firstOrNew(
        this::TInsert $attributes,
        ?this::TUpdate $values = null,
    ): Awaitable<TModel> {
        throw new \LogicException(
            \get_class($this).' has no typed rows for this method',
        );
    }

    public function firstOrCreate(
        this::TInsert $attributes,
        ?this::TUpdate $values = null,
    ): Awaitable<TModel> {
        throw new \LogicException(
            \get_class($this).' has no typed rows for this method',
        );
    }

    public function updateOrCreate(
        this::TInsert $attributes,
        this::TUpdate $values,
    ): Awaitable<TModel> {
        throw new \LogicException(
            \get_class($this).' has no typed rows for this method',
        );
    }

    // Laravel's incrementOrCreate: create the row, or increment the
    // column of the existing one. Laravel merges the column's default into
    // the values; the default here is part of the typed rows.
    // Laravel's incrementOrCreate: a new row starts the column at $default,
    // and an existing row's column steps by $step.
    public async function incrementOrCreate<T as ?num>(
        this::TInsert $attributes,
        Label<TFields, \Hacklar\Column<T>> $column,
        num $default = 1,
        num $step = 1,
        ?this::TUpdate $values = null,
    ): Awaitable<TModel> {
        $instance = await $this->firstOrCreate($attributes, $values);
        invariant(
            $instance is Model<_, _, _, _, _>,
            'Expected an Eloquent model',
        );
        $key = $instance->getKey();
        invariant($key is arraykey, 'Expected a model key');
        if ($instance->wasRecentlyCreated) {
            await $this->clone()
                ->whereKey($key)
                ->writeFields(dict[
                    $this->column($column)->name() =>
                        $default is int ? $default : (float)$default,
                ]);
        } else {
            await $this->clone()->whereKey($key)->increment($column, $step);
        }
        await $instance->refresh();
        return $instance;
    }

    public function update(this::TUpdate $values): Awaitable<int> {
        throw new \LogicException(
            \get_class($this).' has no typed rows for this method',
        );
    }

    public function upsert(
        vec<this::TInsert> $values,
        vec<\Hacklar\UpsertColumn<TFields>> $uniqueBy,
        ?vec<\Hacklar\UpsertColumn<TFields>> $update = null,
    ): Awaitable<int> {
        if (C\is_empty($values))
            return async {
                return 0;
            };
        throw new \LogicException(
            \get_class($this).' has no typed rows for this method',
        );
    }

    // Laravel's fillForInsert: the rows as models would save them, with
    // unique ids and timestamps filled in.
    public function fillForInsert(
        vec<this::TInsert> $values,
    ): vec<dict<string, \HackCompat\Scalar>> {
        return Vec\map($values, $row ==> {
            $model = $this->make($row);
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected an Eloquent model',
            );
            $model->setUniqueIds();
            if ($model->usesTimestamps()) $model->updateTimestamps();
            return $model->getAttributes();
        });
    }

    public async function fillAndInsert(
        vec<this::TInsert> $values,
    ): Awaitable<bool> {
        if (C\is_empty($values)) return true;
        $builder = $this->applyBeforeQueryCallbacks();
        await $builder->db->execute(
            $builder->getGrammar()
                ->compileInsert(static::TABLE, $this->fillForInsert($values)),
        );
        return true;
    }

    public async function fillAndInsertOrIgnore(
        vec<this::TInsert> $values,
    ): Awaitable<int> {
        if (C\is_empty($values)) return 0;
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->db->execute(
            $builder->getGrammar()->compileInsertOrIgnore(
                static::TABLE,
                $this->fillForInsert($values),
            ),
        );
        return $result['affected'];
    }

    public async function fillAndInsertGetId(
        this::TInsert $values,
    ): Awaitable<int> {
        $builder = $this->applyBeforeQueryCallbacks();
        $row = $this->fillForInsert(vec[$values]);
        $sql = $builder->getGrammar()
            ->compileInsertGetId(static::TABLE, $row[0], null);
        return await $builder->getProcessor()
            ->processInsertGetId($builder->db, $sql, null);
    }

    public async function getModels(): Awaitable<vec<TModel>> {
        $result = await $this->read($this->selectModel());
        return
            await $this->hydrate($this->withoutGroupLimitKeys($result['rows']));
    }

    public function get(): Awaitable<vec<TModel>> {
        return $this->getModelsWithRelations($this->applyScopes());
    }

    private async function getModelsWithRelations(
        Builder<TFields, TModel, TRelations> $query,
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
        vec<TModel> $result,
    ): Awaitable<vec<TModel>> {
        foreach ($this->afterQueryCallbacks as $callback) {
            $next = $callback($result);
            if ($next is Awaitable<_>) $next = await $next;
            if ($next is nonnull) $result = $next;
        }
        return $result;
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
                $builder->limit($perPage)->offset($offset),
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
            $builder->limit($perPage + 1)
                ->offset(self::paginationOffset($page, $perPage)),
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

    // Laravel's Eloquent latest(): without a column, the model's created_at.
    <<__Override>>
    public function latest<T>(
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
    ): this {
        if ($column is nonnull) return parent::latest($column);
        $this->orders[$this->createdAtForOrdering()] = \Hacklar\Direction::DESC;
        return $this;
    }

    // Laravel's Eloquent oldest(): without a column, the model's created_at.
    <<__Override>>
    public function oldest<T>(
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
    ): this {
        if ($column is nonnull) return parent::oldest($column);
        $this->orders[$this->createdAtForOrdering()] = \Hacklar\Direction::ASC;
        return $this;
    }

    private function createdAtForOrdering(): string {
        $model = $this->getModel();
        $column = $model is Model<_, _, _, _, _>
            ? $model->getCreatedAtColumn()
            : null;
        invariant(
            $column is nonnull,
            'latest() and oldest() without a column need a created_at column',
        );
        return $column;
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
                // Qualified like the ORDER BY, so a joined query's cursor
                // column is not ambiguous.
                $clause[] = $builder->compareColumn(
                    $column,
                    $ascending
                        ? \Hacklar\Comparison::GT
                        : \Hacklar\Comparison::LT,
                    $value,
                );
                $alternatives[] = \Hacklar\Sql::allOf($clause);
                $equal[] = $builder->compareColumn(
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

    // The rows a write changes: its where clauses, or for a limited,
    // joined or derived query, the primary keys that query selects.
    private function writePredicate(): \Hacklar\Sql {
        if (
            $this->take is null &&
            ($this->skip ?? 0) === 0 &&
            !$this->isJoined() &&
            $this->fromExpression is null &&
            $this->alias is null
        )
            return $this->predicate();
        $keys = \HH\Lib\Vec\map(
            static::PRIMARY_KEY,
            $key ==> \Hacklar\Sql::identifier($key),
        );
        invariant(!C\is_empty($keys), 'A limited write requires a primary key');
        $columns = \Hacklar\Sql::join($keys, \Hacklar\Sql::raw(', '));
        $selected = $this->selectSql(\Hacklar\Sql::join(
            \HH\Lib\Vec\map(
                static::PRIMARY_KEY,
                $key ==> $this->columnSql($key),
            ),
            \Hacklar\Sql::raw(', '),
        ));
        return (C\count($keys) === 1 ? $columns : $columns->parens())
            ->then(\Hacklar\Sql::raw(' IN (SELECT * FROM '))
            ->then($selected->parens())
            ->then(\Hacklar\Sql::raw(' AS lara_write_rows)'));
    }

    public async function touch<TColumn as ?string>(
        ?Label<TFields, \Hacklar\Column<TColumn>> $column = null,
    ): Awaitable<?int> {
        $model = $this->getModel();
        if (!($model is Model<_, _, _, _, _>)) return null;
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
        if (!($model is Model<_, _, _, _, _>) || !$model->usesTimestamps())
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

    // Laravel's update(['column->path' => $value]): sets the JSON path in
    // each matching row's document, with the update timestamp.
    public async function updateJsonPath<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        \Hacklar\JsonScalar $value,
    ): Awaitable<int> {
        $name = $this->column($key)->name();
        invariant(
            C\contains(static::UPDATE_FIELDS, $name) &&
                !C\contains_key(static::ENCRYPTED, $name),
            'A JSON path update requires a writable unencrypted column',
        );
        $builder = $this->applyScopes();
        $field = Sql::identifier($name);
        return await $builder->writeFields(
            $builder->addUpdatedAtColumn(dict[]),
            null,
            vec[
                $field->then(Sql::raw(' = '))
                    ->then(
                        $builder->getGrammar()
                            ->compileJsonSet($field, $path, $value),
                    ),
            ],
        );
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
        vec<Sql> $assignments = vec[],
    ): Awaitable<int> {
        $predicate = $this->writePredicate();
        if ($expected is nonnull)
            $predicate = Sql::allOf(vec[$predicate, $expected]);
        if (!C\is_empty($values))
            $assignments[] = \Hacklar\Writes::assignments($values);
        $sql = \Hacklar\Sql::raw('UPDATE ')
            ->then(\Hacklar\Sql::identifier(static::TABLE))
            ->then(\Hacklar\Sql::raw(' SET '))
            ->then(\Hacklar\Sql::join($assignments, \Hacklar\Sql::raw(', ')))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then($predicate);
        $r = await $this->db->execute($sql);
        return $r['affected'];
    }

    public function onDelete(
        (function(
            Builder<TFields, TModel, TRelations>,
        ): Awaitable<int>) $callback,
    ): void {
        $this->onDelete = $callback;
    }

    // Generated queries delete through deleteRows(), or soft delete.
    public function delete(): Awaitable<int> {
        return $this->deleteRows();
    }

    // The primary keys of the query's rows, as Laravel plucks the qualified
    // key.
    public async function modelKeys(): Awaitable<vec<arraykey>> {
        $keys = vec[];
        foreach (await $this->get() as $model) {
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected an Eloquent model',
            );
            $key = $model->getKey();
            if ($key is arraykey) $keys[] = $key;
        }
        return $keys;
    }

    // The row count for a paginator: the query without its order, limit
    // and offset.
    public function getCountForPagination(): Awaitable<int> {
        return $this->cloneWithout(vec['orders', 'limit', 'offset'])->count();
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
        // A limited, joined or derived delete removes the selected keys, as
        // Laravel's grammars compile DELETE ... LIMIT and joined deletes for
        // drivers without them.
        $grammar = $builder->getGrammar();
        $sql = $builder->oneOfMany is null &&
            (
                $builder->take is nonnull ||
                ($builder->skip ?? 0) > 0 ||
                $builder->isJoined() ||
                $builder->fromExpression is nonnull ||
                $builder->alias is nonnull
            )
            ? $grammar->compileDelete(shape(
                'table' => static::TABLE,
                'joins' => vec[],
                'where' => $builder->writePredicate(),
            ))
            : \Hacklar\Sql::raw('DELETE')->then($builder->fromWhere());
        $result = await $this->db->execute($sql);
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

    // A copy without query parts, eager loads, aggregates or after-query
    // callbacks; the global scopes stay, as on the model's new query.
    <<__Override>>
    public function newQuery(): this {
        $query = parent::newQuery();
        $query->eagerLoad = dict[];
        $query->aggregateProjections = dict[];
        $query->afterQueryCallbacks = vec[];
        $query->oneOfMany = null;
        return $query;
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
        Label<TRelations, \Hacklar\NamedRelation<TModel>> ...$relations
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

    protected function primaryKeyName(): string {
        invariant(
            C\count(static::PRIMARY_KEY) === 1,
            'Key lookups need a single primary key',
        );
        return static::PRIMARY_KEY[0];
    }

    // Laravel's whereKey(): one key compares with =, a list with IN.
    public function whereKey(\HackCompat\ModelKeys $id): this {
        return $this->whereRaw($this->keyConstraint($id, false));
    }

    public function orWhereKey(\HackCompat\ModelKeys $id): this {
        return $this->orWhereRaw($this->keyConstraint($id, false));
    }

    public function whereKeyNot(\HackCompat\ModelKeys $id): this {
        return $this->whereRaw($this->keyConstraint($id, true));
    }

    public function orWhereKeyNot(\HackCompat\ModelKeys $id): this {
        return $this->orWhereRaw($this->keyConstraint($id, true));
    }

    private function keyConstraint(\HackCompat\ModelKeys $id, bool $not): Sql {
        $key = $this->primaryKeyName();
        if ($id is vec<_>) {
            // As Laravel's whereIn/whereNotIn, no keys match nothing, and
            // excluding no keys matches everything.
            if (C\is_empty($id))
                return $not ? Sql::raw('1 = 1') : Sql::raw('0 = 1');
            $in = Sql::inList($key, $id);
            return $not ? Sql::raw('NOT ')->then($in->parens()) : $in;
        }
        return Sql::compare(
            $key,
            $not ? \Hacklar\Comparison::NE : \Hacklar\Comparison::EQ,
            $id,
        );
    }

    // Laravel's except: leaves the given models out by primary key.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function except(TModel ...$models): this {
        $key = $this->primaryKeyName();
        foreach ($models as $model) {
            $id = $this->getModelAttributes($model)[$key] ?? null;
            if ($id is int || $id is float || $id is string)
                $this->whereKeyNot($id);
        }
        return $this;
    }

    // Laravel keeps the base query in a separate object; here the Eloquent
    // builder extends the query builder, so the base query is the builder.
    public function getQuery(): \Illuminate\Database\Query\Builder<TFields> {
        return $this;
    }

    // The base query with the global scopes applied.
    public function toBase(): \Illuminate\Database\Query\Builder<TFields> {
        return $this->applyScopes();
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

    // Kept on the builder rather than BuildsQueries: Hakana does not
    // resolve the trait's TModel in their forwarders' generator types.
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

    // Streams every model of one query.
    public async function cursor(): AsyncGenerator<int, TModel, void> {
        $prevent = \Illuminate\Database\Eloquent\Model::preventsLazyLoading();
        foreach (await $this->get() as $index => $model) {
            // As Laravel's cursor(): each model is hydrated alone, so strict
            // mode applies to it even when there is only one.
            if ($model is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>)
                $model->preventsLazyLoading = $prevent;
            yield $index => $model;
        }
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
