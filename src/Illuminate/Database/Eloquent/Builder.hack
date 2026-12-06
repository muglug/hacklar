namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Str, Vec};

use type HH\EnumClass\Label;
use type HH\MemberOf;
use type Illuminate\Database\MultipleRecordsFoundException;
use type Illuminate\Pagination\{
    Cursor,
    CursorPaginator,
    CursorPosition,
    LengthAwarePaginator,
    Paginator,
};
type OneOfManyAggregate<TFields> =
    (MemberOf<TFields, \Lara\NamedColumn>, \Lara\Direction);
type OneOfManyConstraint = shape(
    'partition' => string,
    'order' => \Lara\Sql,
    'predicates' => vec<\Lara\Sql>,
    'winnerPredicate' => \Lara\Sql,
);

abstract class Builder<TFields, TModel> {
    abstract const string TABLE;
    abstract const vec<string> FIELDS;
    abstract const vec<string> PRIMARY_KEY;
    const vec<string> UPDATE_FIELDS = vec[];
    const dict<string, string> ENCRYPTED = dict[];
    abstract protected function column<T>(
        Label<TFields, \Lara\Column<T>> $key,
    ): \Lara\Column<T>;
    abstract protected function newModelFromBuilder(
        \Lara\RawRow $row,
    ): Awaitable<TModel>;
    abstract public function getModel(): TModel;
    abstract protected function getDefaultPerPage(): int;
    abstract protected function getModelAttributes(TModel $model): \Lara\RawRow;

    private dict<string, vec<\Lara\EagerLoad<TModel>>> $eagerLoad = dict[];
    private dict<string, GlobalScope<TFields, TModel>> $scopes = dict[];
    private vec<string> $removedScopes = vec[];
    private bool $applyingScopes = false;
    private ?(function(Builder<TFields, TModel>): Awaitable<int>) $onDelete =
        null;
    private vec<\Lara\Sql> $clauses = vec[];
    private ?OneOfManyConstraint $oneOfMany = null;
    private dict<string, \Lara\Direction> $orders = dict[];
    private dict<string, \Lara\Sql> $orderExpressions = dict[];
    private ?int $take = null;
    private ?int $skip = null;
    private bool $locking = false;

    private bool $useWritePdo = false;

    public function __construct(protected \Lara\Executor $db) {}

    public function with(\Lara\EagerLoad<TModel> ...$relations): this {
        foreach ($relations as $relation) {
            $name = $relation->name();
            $this->eagerLoad[$name] ??= vec[];
            $this->eagerLoad[$name][] = $relation;
        }
        return $this;
    }

    public function without(\Lara\NamedRelation<TModel> ...$relations): this {
        foreach ($relations as $relation)
            unset($this->eagerLoad[$relation->name()]);
        return $this;
    }

    public function withOnly(\Lara\EagerLoad<TModel> ...$relations): this {
        $this->eagerLoad = dict[];
        return $this->with(...$relations);
    }

    public function withGlobalScope(
        string $identifier,
        GlobalScope<TFields, TModel> $scope,
    ): this {
        $this->scopes[$identifier] = $scope;
        if ($scope is SoftDeletingScope<_, _>) {
            $scope->extend(
                $this,
                ($builder, $columns) ==> $builder->updateFields($columns),
            );
        }
        return $this;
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
        return $this->condition(\Lara\Sql::allOf($added)->parens());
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
                $winner['predicates'][] = \Lara\Sql::allOf($added)->parens();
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
        return $db is \Lara\SavepointExecutor
            ? $db->withSavepointIfNeeded($work)
            : $work();
    }

    public function useWritePdo(): this {
        $this->useWritePdo = true;
        return $this;
    }

    private function read(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
        return \Lara\ReadWriteConnection::read(
            $this->db,
            $sql,
            $this->useWritePdo,
        );
    }

    private function condition(\Lara\Sql $clause): this {
        $next = $this;
        $next->clauses[] = $clause;
        return $next;
    }

    public function where<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
        T $value,
        \Lara\Comparison $operator = \Lara\Comparison::EQ,
    ): this {
        return $this->condition(
            \Lara\Sql::compare($this->column($key)->name(), $operator, $value),
        );
    }

    public function whereRaw(\Lara\Sql $sql): this {
        return $this->condition($sql);
    }

    public function whereBetween<T as ?num>(
        Label<TFields, \Lara\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        invariant(
            $low is nonnull && $high is nonnull,
            'BETWEEN needs two bounds',
        );
        return $this->condition(
            \Lara\Sql::between($this->column($key)->name(), $low, $high),
        );
    }

    public function whereLike<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        string $pattern,
    ): this {
        return $this->condition(
            \Lara\Sql::like($this->column($key)->name(), $pattern),
        );
    }

    private function document<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
    ): \Lara\Sql {
        return \Illuminate\Database\Query\Builder::column(
            static::TABLE,
            $this->column($key)->name(),
        );
    }

    public function whereJsonEq<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<arraykey> $path,
        \Lara\JsonScalar $expected,
    ): this {
        return $this->condition(\Lara\JsonQuery::eq(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $expected,
        ));
    }

    public function whereJsonIn<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Lara\JsonScalar> $values,
    ): this {
        $document = $this->document($key);
        $dialect = $this->db->dialect();
        return $this->condition(\Lara\Sql::anyOf(
            \HH\Lib\Vec\map(
                $values,
                $value ==>
                    \Lara\JsonQuery::eq($dialect, $document, $path, $value),
            ),
        ));
    }

    public function whereJsonHasKey<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<arraykey> $path,
        bool $present = true,
    ): this {
        return $this->condition(\Lara\JsonQuery::hasKey(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $present,
        ));
    }

    public function whereJsonContains<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Lara\JsonScalar> $values,
        bool $present = true,
    ): this {
        return $this->condition(\Lara\JsonQuery::contains(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $values,
            $present,
        ));
    }

    public function whereJsonLength<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<arraykey> $path,
        \Lara\Comparison $comparison,
        int $length,
    ): this {
        return $this->condition(\Lara\JsonQuery::length(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $comparison,
            $length,
        ));
    }

    public async function pluckJson<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<arraykey> $path,
    ): Awaitable<vec<mixed>> {
        $projection = \Lara\JsonQuery::projection(
            $this->db->dialect(),
            $this->document($key),
            $path,
        )
            ->then(\Lara\Sql::raw(' AS lara_json_value'));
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
                $matches[] = \Lara\Sql::like($column, '%'.$escaped.'%')
                    ->then(\Lara\Sql::raw(' ESCAPE '))
                    ->then(\Lara\Sql::value('!'));
            }
            $query = $query->condition(\Lara\Sql::anyOf($matches));
        }
        return $query;
    }

    public function whereIn<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<T> $values,
    ): this {
        return $this->condition(
            \Lara\Sql::inList($this->column($key)->name(), $values),
        );
    }

    public function whereInQuery<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
        \Illuminate\Database\Query\Builder $query,
    ): this {
        return $this->whereInSubquery($key, $query->toSql());
    }

    protected function whereInSubquery<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
        \Lara\Sql $query,
    ): this {
        return $this->condition(
            \Lara\Sql::identifier($this->column($key)->name())
                ->then(\Lara\Sql::raw(' IN '))
                ->then($query->parens()),
        );
    }

    public function relatedKeys<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
    ): \Lara\Sql {
        $builder = $this->applyScopes();
        invariant(
            !$builder->locking,
            'A related-model predicate cannot lock rows',
        );
        $selected = $builder->select(
            \Lara\Sql::identifier($this->column($key)->name()),
        );
        // MySQL requires a derived table if a subquery used by IN has a LIMIT.
        return $builder->take is null
            ? $selected
            : \Lara\Sql::raw('SELECT * FROM ')->then($selected->parens())
                ->then(\Lara\Sql::raw(' AS related_keys'));
    }

    public function anyOf((function(this): this) $group): this {
        return $this->condition(\Lara\Sql::anyOf($this->grouped($group)));
    }

    protected function allOf((function(this): this) $group): this {
        return $this->condition(\Lara\Sql::allOf($this->grouped($group)));
    }

    protected function negate((function(this): this) $group): this {
        return $this->condition(
            \Lara\Sql::raw('NOT COALESCE(')
                ->then(\Lara\Sql::allOf($this->grouped($group)))
                ->then(\Lara\Sql::raw(', 0)')),
        );
    }

    private function grouped((function(this): this) $group): vec<\Lara\Sql> {
        $empty = clone $this;
        $empty->clauses = vec[];
        return $group($empty)->clauses;
    }

    public function orderBy<T>(
        Label<TFields, \Lara\Column<T>> $key,
        \Lara\Direction $direction = \Lara\Direction::ASC,
    ): this {
        $next = $this;
        $name = $this->column($key)->name();
        $next->orders[$name] = $direction;
        return $next;
    }

    public function orderByJson<T as ?string>(
        Label<TFields, \Lara\Column<T>> $key,
        vec<arraykey> $path,
        \Lara\Direction $direction = \Lara\Direction::ASC,
    ): this {
        $next = $this;
        $name =
            $this->column($key)->name().'->'.(\json_encode($path) as string);
        $next->orders[$name] = $direction;
        $next->orderExpressions[$name] =
            \Lara\JsonQuery::scalar($this->document($key), $path);
        return $next;
    }

    protected function pageBy<T as arraykey>(
        Label<TFields, \Lara\Column<T>> $key,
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
            : $page->where($key, $cursor, \Lara\Comparison::GT);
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
            $this->db is \Lara\Transaction &&
                $this->db->dialect() === \Lara\Dialect::MYSQL,
            'FOR UPDATE requires a MySQL transaction',
        );
        $next = $this;
        $next->locking = $this->db->dialect() === \Lara\Dialect::MYSQL;
        return $next;
    }

    public function whereOneOfMany<TGroup as ?arraykey, TValue as \Lara\Scalar>(
        \Lara\Column<TGroup> $group,
        ?Label<TFields, \Lara\Column<TValue>> $rank,
        \Lara\Direction $direction,
        vec<TGroup> $keys,
        ?\Lara\Direction $tieDirection = null,
    ): this {
        if ($rank is null) {
            return $this->constrainOneOfMany($group, $keys, dict[], $direction);
        }
        return $this->constrainOneOfMany(
            $group,
            $keys,
            dict[$this->column($rank)->name() => $direction],
            $tieDirection ?? $direction,
        );
    }

    public function whereOneOfManyColumns<TGroup as ?arraykey>(
        \Lara\Column<TGroup> $group,
        vec<TGroup> $keys,
        vec<OneOfManyAggregate<TFields>> $columns,
    ): void {
        $directions = dict[];
        foreach ($columns as list($column, $direction))
            $directions[$column->name()] = $direction;
        $this->constrainOneOfMany(
            $group,
            $keys,
            $directions,
            \Lara\Direction::DESC,
        );
    }

    private function constrainOneOfMany<TGroup as ?arraykey>(
        \Lara\Column<TGroup> $group,
        vec<TGroup> $keys,
        dict<string, \Lara\Direction> $directions,
        \Lara\Direction $tieDirection,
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
            $present = \Lara\Sql::compare($field, \Lara\Comparison::NE, null);
            // Keep the best prefix even when it has no non-null next rank.
            $orders[] = $present->parens()->then(\Lara\Sql::raw(' DESC'));
            $orders[] = \Lara\Sql::identifier($field)->then(
                $sort === \Lara\Direction::ASC
                    ? \Lara\Sql::raw(' ASC')
                    : \Lara\Sql::raw(' DESC'),
            );
            $required[] = $present;
        }
        $partition = $group->name();
        $this->oneOfMany = shape(
            'partition' => $partition,
            'order' => \Lara\Sql::join($orders, \Lara\Sql::raw(', ')),
            'predicates' => vec[\Lara\Sql::inList($partition, $keys)],
            'winnerPredicate' => \Lara\Sql::allOf($required),
        );
        return $this;
    }

    private function predicate(): \Lara\Sql {
        $predicate = \Lara\Sql::allOf($this->clauses);
        $winner = $this->oneOfMany;
        if ($winner is null) return $predicate;
        $primary = \Lara\Sql::join(
            Vec\map(static::PRIMARY_KEY, \Lara\Sql::identifier<>),
            \Lara\Sql::raw(', '),
        );
        $selected = $this->oneOfManyRows($winner, $primary);
        $matches = (
            C\count(static::PRIMARY_KEY) === 1 ? $primary : $primary->parens()
        )->then(\Lara\Sql::raw(' IN '))
            ->then($selected->parens());
        return C\is_empty($this->clauses)
            ? $matches
            : \Lara\Sql::allOf(vec[$matches, $predicate->parens()]);
    }

    private function fromWhere(): \Lara\Sql {
        $winner = $this->oneOfMany;
        if ($winner is null || $this->locking)
            return $this->fromPredicate($this->predicate());
        return \Lara\Sql::raw(' FROM ')
            ->then(
                $this->oneOfManyRows($winner, $this->modelColumns())->parens(),
            )
            ->then(\Lara\Sql::raw(' AS '))
            ->then(\Lara\Sql::identifier(static::TABLE))
            ->then(\Lara\Sql::raw(' WHERE '))
            ->then(\Lara\Sql::allOf($this->clauses));
    }

    private function oneOfManyRows(
        OneOfManyConstraint $winner,
        \Lara\Sql $projection,
    ): \Lara\Sql {
        return $this->rankedRows(
            $projection,
            \Lara\Sql::identifier($winner['partition']),
            $winner['order'],
            $this->fromPredicate(\Lara\Sql::allOf($winner['predicates'])),
            $winner['winnerPredicate'],
        );
    }

    private function fromPredicate(\Lara\Sql $predicate): \Lara\Sql {
        return \Lara\Sql::raw(' FROM ')
            ->then(\Lara\Sql::identifier(static::TABLE))
            ->then(\Lara\Sql::raw(' WHERE '))
            ->then($predicate);
    }

    private function select(\Lara\Sql $columns): \Lara\Sql {
        $sql =
            \Lara\Sql::raw('SELECT ')->then($columns)->then($this->fromWhere());
        if (!C\is_empty($this->orders)) {
            $sql = $sql->then(\Lara\Sql::raw(' ORDER BY '))
                ->then($this->orderSql());
        }
        if ($this->take is nonnull)
            $sql = $sql->then(\Lara\Sql::raw(' LIMIT '))
                ->then(\Lara\Sql::value($this->take));
        if ($this->skip is nonnull && $this->skip > 0)
            $sql = $sql->then(\Lara\Sql::raw(' OFFSET '))
                ->then(\Lara\Sql::value($this->skip));
        if ($this->locking) $sql = $sql->then(\Lara\Sql::raw(' FOR UPDATE'));
        return $sql;
    }

    private function orderSql(): \Lara\Sql {
        $orders = vec[];
        foreach ($this->orders as $column => $direction)
            $orders[] = (
                $this->orderExpressions[$column] ??
                \Lara\Sql::identifier($column)
            )->then(
                $direction === \Lara\Direction::ASC
                    ? \Lara\Sql::raw(' ASC')
                    : \Lara\Sql::raw(' DESC'),
            );
        return \Lara\Sql::join($orders, \Lara\Sql::raw(', '));
    }

    protected async function selectFields(
        vec<string> $names,
    ): Awaitable<vec<\Lara\RawRow>> {
        $fields = vec[];
        foreach ($names as $name)
            $fields[] = \Lara\Sql::identifier($name);
        $builder = $this->applyScopes();
        $result = await $builder->read(
            $builder->select(\Lara\Sql::join($fields, \Lara\Sql::raw(', '))),
        );
        return $result['rows'];
    }

    public function toSql(): \Lara\Sql {
        return $this->applyScopes()->select($this->modelColumns());
    }

    private function modelColumns(): \Lara\Sql {
        $fields = vec[];
        foreach (static::FIELDS as $name)
            $fields[] = \Lara\Sql::identifier($name);
        return \Lara\Sql::join($fields, \Lara\Sql::raw(', '));
    }

    public async function hydrate(
        vec<\Lara\RawRow> $items,
    ): Awaitable<vec<TModel>> {
        $models = vec[];
        foreach ($items as $item)
            $models[] = await $this->newModelFromBuilder($item);
        return $models;
    }

    public async function getModels(): Awaitable<vec<TModel>> {
        $result = await $this->read($this->select($this->modelColumns()));
        return await $this->hydrate($result['rows']);
    }

    public function get(): Awaitable<vec<TModel>> {
        return $this->applyScopes()->getModelsWithRelations();
    }

    private async function getModelsWithRelations(): Awaitable<vec<TModel>> {
        return await $this->eagerLoadRelations(await $this->getModels());
    }

    public async function eagerLoadRelations(
        vec<TModel> $models,
    ): Awaitable<vec<TModel>> {
        if (C\is_empty($models) || C\is_empty($this->eagerLoad)) return $models;
        $state = new \Lara\EagerLoadState();
        foreach ($this->eagerLoad as $selections)
            foreach ($selections as $selection)
                await $selection->eagerLoad($this->db, $models, $state);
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
        Label<TFields, \Lara\Column<T>> $key,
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
            $fields[] = \Lara\Sql::identifier($name);
        $projection = \Lara\Sql::join($fields, \Lara\Sql::raw(', '));
        $sql = $builder->rankedRows(
            $projection,
            \Lara\Sql::identifier($builder->column($key)->name()),
            $builder->orderSql(),
            $builder->fromWhere(),
        );
        $rows = await $builder->read($sql);
        return await $builder->eagerLoadRelations(
            await $builder->hydrate($rows['rows']),
        );
    }

    private function rankedRows(
        \Lara\Sql $projection,
        \Lara\Sql $partition,
        \Lara\Sql $order,
        \Lara\Sql $from,
        ?\Lara\Sql $winnerPredicate = null,
    ): \Lara\Sql {
        $rank = '__lara_relation_rank';
        while (C\contains(static::FIELDS, $rank))
            $rank .= '_';
        $rankField = \Lara\Sql::identifier($rank);
        $inner = \Lara\Sql::raw('SELECT ')
            ->then(
                $winnerPredicate is null ? $projection : $this->modelColumns(),
            )
            ->then(\Lara\Sql::raw(', ROW_NUMBER() OVER (PARTITION BY '))
            ->then($partition)
            ->then(\Lara\Sql::raw(' ORDER BY '))
            ->then($order)
            ->then(\Lara\Sql::raw(') AS '))
            ->then($rankField)
            ->then($from);
        $selected = \Lara\Sql::raw('SELECT ')->then($projection)
            ->then(\Lara\Sql::raw(' FROM '))
            ->then($inner->parens())
            ->then(\Lara\Sql::raw(' AS ranked_relations WHERE '))
            ->then($rankField)
            ->then(\Lara\Sql::raw(' = 1'));
        return $winnerPredicate is null
            ? $selected
            : $selected->then(\Lara\Sql::raw(' AND '))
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
        $offset = \Lara\Pagination::offset($page, $perPage);
        $builder = $this->applyScopes();
        if ($total is null) $total = await $builder->count();
        $models = vec[];
        if ($total !== 0)
            $models = await $builder->limit($perPage, $offset)
                ->getModelsWithRelations();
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
        $models = await $builder
            ->limit($perPage + 1, \Lara\Pagination::offset($page, $perPage))
            ->getModelsWithRelations();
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
                $builder->orders[$key] = \Lara\Direction::ASC;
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
                \Lara\Pagination::legacyCursor($cursor, $builder->orders);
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
                    ($direction === \Lara\Direction::ASC) !== $previous;
                $value = $values[C\count($equal)];
                invariant($value is nonnull, 'Cursor columns must be non-null');
                $clause = $equal;
                $clause[] = \Lara\Sql::compare(
                    $column,
                    $ascending ? \Lara\Comparison::GT : \Lara\Comparison::LT,
                    $value,
                );
                $alternatives[] = \Lara\Sql::allOf($clause);
                $equal[] =
                    \Lara\Sql::compare($column, \Lara\Comparison::EQ, $value);
                $page->orders[$column] =
                    $ascending ? \Lara\Direction::ASC : \Lara\Direction::DESC;
            }
            $page = $page->condition(\Lara\Sql::anyOf($alternatives));
        }
        return new CursorPaginator<TModel>(
            await $page->getModelsWithRelations(),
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
            \Lara\Sql::raw('SELECT COUNT(*) AS n')->then($builder->fromWhere()),
        );
        return \Lara\Value::integer($r['rows'][0]['n'] ?? null);
    }

    public async function countDistinct<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
    ): Awaitable<int> {
        $field = \Lara\Sql::identifier($this->column($key)->name());
        $value = await $this->aggregate(
            \Lara\Sql::raw('COUNT(DISTINCT ')->then($field)
                ->then(\Lara\Sql::raw(')')),
        );
        return \Lara\Value::integer($value);
    }

    public async function exists(): Awaitable<bool> {
        $builder = $this->applyScopes();
        if ($builder->take === 0) return false;
        $result = await $builder->read(
            $builder->limit(1, $builder->skip ?? 0)
                ->select(\Lara\Sql::raw('1')),
        );
        return !C\is_empty($result['rows']);
    }

    public async function sum<T as ?num>(
        Label<TFields, \Lara\Column<T>> $key,
    ): Awaitable<num> {
        $value = await $this->aggregate(
            $this->aggregateField($key, \Lara\Sql::raw('SUM')),
        );
        return $value is null ? 0 : \Lara\Value::number($value);
    }

    public async function average<T as ?num>(
        Label<TFields, \Lara\Column<T>> $key,
    ): Awaitable<?float> {
        $value = await $this->aggregate(
            $this->aggregateField($key, \Lara\Sql::raw('AVG')),
        );
        return $value is null ? null : \Lara\Value::decimalFloat($value);
    }

    public function min<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
    ): Awaitable<?T> {
        return $this->extreme($key, \Lara\Sql::raw('MIN'));
    }

    public function max<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
    ): Awaitable<?T> {
        return $this->extreme($key, \Lara\Sql::raw('MAX'));
    }

    private async function extreme<T as \Lara\Scalar>(
        Label<TFields, \Lara\Column<T>> $key,
        \Lara\Sql $function,
    ): Awaitable<?T> {
        $value = await $this->aggregate($this->aggregateField($key, $function));
        if ($value is null) return null;
        $column = $this->column($key);
        return $column->read(dict[$column->name() => $value]);
    }

    private function aggregateField<T>(
        Label<TFields, \Lara\Column<T>> $key,
        \Lara\Sql $function,
    ): \Lara\Sql {
        return $function->then(
            \Lara\Sql::identifier($this->column($key)->name())->parens(),
        );
    }

    private async function aggregate(\Lara\Sql $expression): Awaitable<mixed> {
        $builder = $this->applyScopes();
        $result = await $builder->read(
            \Lara\Sql::raw('SELECT ')->then($expression)
                ->then(\Lara\Sql::raw(' AS stat_value'))
                ->then($builder->fromWhere()),
        );
        return $result['rows'][0]['stat_value'] ?? null;
    }

    public static function emptyStats(): \Lara\NumericStats {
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
        Label<TFields, \Lara\Column<TGroup>> $groupKey,
        Label<TFields, \Lara\Column<T>> $valueKey,
    ): Awaitable<dict<arraykey, \Lara\NumericStats>> {
        $group = $this->column($groupKey);
        $groupField = \Lara\Sql::identifier($group->name());
        $valueField =
            \Lara\Sql::identifier($this->column($valueKey)->name())->parens();
        $projection = \Lara\Sql::join(
            vec[
                $groupField->then(\Lara\Sql::raw(' AS lara_group')),
                \Lara\Sql::raw('COUNT(*) AS lara_count'),
                \Lara\Sql::raw('COUNT')->then($valueField)
                    ->then(\Lara\Sql::raw(' AS lara_count_values')),
                \Lara\Sql::raw('SUM')->then($valueField)
                    ->then(\Lara\Sql::raw(' AS lara_sum')),
                \Lara\Sql::raw('AVG')->then($valueField)
                    ->then(\Lara\Sql::raw(' AS lara_avg')),
                \Lara\Sql::raw('MIN')->then($valueField)
                    ->then(\Lara\Sql::raw(' AS lara_min')),
                \Lara\Sql::raw('MAX')->then($valueField)
                    ->then(\Lara\Sql::raw(' AS lara_max')),
            ],
            \Lara\Sql::raw(', '),
        );
        $builder = $this->applyScopes();
        $sql = \Lara\Sql::raw('SELECT ')->then($projection)
            ->then($builder->fromWhere())
            ->then(\Lara\Sql::raw(' GROUP BY '))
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
                'count' => \Lara\Value::integer($row['lara_count'] ?? null),
                'count_values' =>
                    \Lara\Value::integer($row['lara_count_values'] ?? null),
                'sum' => \Lara\Value::number($row['lara_sum'] ?? 0),
                'average' => $average is null
                    ? null
                    : \Lara\Value::decimalFloat($average),
                'min' =>
                    $minimum is null ? null : \Lara\Value::number($minimum),
                'max' =>
                    $maximum is null ? null : \Lara\Value::number($maximum),
            );
        }
        return $stats;
    }

    public async function pluck<T>(
        Label<TFields, \Lara\Column<T>> $key,
    ): Awaitable<vec<T>> {
        $column = $this->column($key);
        $builder = $this->applyScopes();
        $result = await $builder->read(
            $builder->select(\Lara\Sql::identifier($column->name())),
        );
        $values = vec[];
        foreach ($result['rows'] as $row)
            $values[] = $column->read($row);
        return $values;
    }

    private function writePredicate(): \Lara\Sql {
        if ($this->take is null && ($this->skip ?? 0) === 0)
            return $this->predicate();
        $keys = \HH\Lib\Vec\map(
            static::PRIMARY_KEY,
            $key ==> \Lara\Sql::identifier($key),
        );
        invariant(!C\is_empty($keys), 'A limited write requires a primary key');
        $columns = \Lara\Sql::join($keys, \Lara\Sql::raw(', '));
        $selected = $this->select($columns);
        return (C\count($keys) === 1 ? $columns : $columns->parens())
            ->then(\Lara\Sql::raw(' IN (SELECT * FROM '))
            ->then($selected->parens())
            ->then(\Lara\Sql::raw(' AS lara_write_rows)'));
    }

    public async function touch<TColumn as ?string>(
        ?Label<TFields, \Lara\Column<TColumn>> $column = null,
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
        dict<string, \Lara\Scalar> $values,
    ): dict<string, \Lara\Scalar> {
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
        dict<string, \Lara\Scalar> $values,
    ): Awaitable<int> {
        $builder = $this->applyScopes();
        return
            await $builder->writeFields($builder->addUpdatedAtColumn($values));
    }

    private async function writeFields(
        dict<string, \Lara\Scalar> $values,
    ): Awaitable<int> {
        $sql = \Lara\Sql::raw('UPDATE ')
            ->then(\Lara\Sql::identifier(static::TABLE))
            ->then(\Lara\Sql::raw(' SET '))
            ->then(\Lara\Writes::assignments($values))
            ->then(\Lara\Sql::raw(' WHERE '))
            ->then($this->writePredicate());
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
            ->execute(\Lara\Sql::raw('DELETE')->then($this->fromWhere()));
        return $result['affected'];
    }
}
