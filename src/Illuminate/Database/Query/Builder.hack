namespace Illuminate\Database\Query;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HH\EnumClass\Label;

// One projected column: a column of this query's table, compiled qualified
// when the query joins other tables, or a checked expression.
type SelectColumn = shape(?'column' => string, ?'expression' => \Hacklar\Sql);

// Laravel's whereFullText() options.
type FullTextOptions = shape(?'mode' => string, ?'expanded' => bool);

/**
 * Builds queries against one table. Columns are enum class labels on the
 * table's generated fields class, so the typechecker rejects unknown columns
 * and mismatched values; raw fragments go through \Hacklar\Sql.
 *
 * Where Laravel takes a string column or table, this builder takes the
 * typed form:
 * - select() and addSelect() take this table's labels; selectRaw(),
 *   selectExpression() and selectSub() add checked expressions with an alias.
 * - Joins take the joined table's query (Users::query($db), aliased with
 *   from()) and a callback that receives a typed JoinClause comparing this
 *   table's labels with the joined table's; the *Where variants compare a
 *   joined column with a value. *Sub and *Lateral take a query and alias.
 * - from() aliases this table; fromSub() and fromRaw() replace it.
 * - union() and unionAll() take another query. Orders, limits and offsets
 *   set after a union apply to the whole union, as in Laravel.
 * - Inserts and updateOrInsert() take the generated row shapes (TInsert and
 *   TUpdate); insertUsing() takes column members and a query.
 * - Bindings travel inside each \Hacklar\Sql fragment, so getRawBindings()
 *   reports them by clause, but Laravel's setBindings(), addBinding() and
 *   mergeBindings(), which pair "?" placeholders in string SQL with values,
 *   have no counterpart.
 * This table's labels compile unqualified in where clauses added before a
 * join; add joins first when a filtered column name is ambiguous.
 */
abstract class Builder<TFields>
    implements \Illuminate\Contracts\Database\Query\Builder {
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Database\Concerns\BuildsWhereDateClauses<TFields>;
    use \Illuminate\Database\Concerns\ExplainsQueries;

    abstract const string TABLE;
    abstract const vec<string> FIELDS;
    // The generated shapes of an inserted row and of an update.
    abstract const type TInsert as shape(...);
    abstract const type TUpdate as shape(...);
    abstract protected function column<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Column<T>;
    // A column of any type, for lists of mixed columns such as select().
    abstract protected function namedColumn(
        Label<TFields, \Hacklar\NamedColumn> $key,
    ): \Hacklar\NamedColumn;

    protected vec<\Hacklar\Sql> $clauses = vec[];
    protected dict<string, \Hacklar\Direction> $orders = dict[];
    protected dict<string, \Hacklar\Sql> $orderExpressions = dict[];
    protected ?int $take = null;
    protected ?int $skip = null;
    protected bool $locking = false;
    protected bool $useWritePdo = false;
    // OR-joined groups that precede the current AND-joined clauses.
    protected vec<\Hacklar\Sql> $disjuncts = vec[];
    protected vec<\Hacklar\Sql> $rawOrders = vec[];
    protected bool $sharedLocking = false;
    protected bool $distinct = false;
    // Laravel's distinct(...$columns): the columns count() counts distinct
    // values of.
    protected vec<string> $distinctColumns = vec[];
    protected vec<\Hacklar\Sql> $groups = vec[];
    protected ?IndexHint $indexHint = null;
    protected ?int $timeout = null;
    // HAVING terms in order, each with whether it joins with OR, as Laravel
    // compiles them: no precedence grouping beyond havingNested.
    protected vec<(bool, \Hacklar\Sql)> $havings = vec[];
    private vec<(function(this): mixed)> $beforeQueryCallbacks = vec[];
    // The projection; null selects every column of the table.
    protected ?vec<SelectColumn> $columns = null;
    // This table's alias, set by from().
    protected ?string $alias = null;
    // A subquery or raw expression that replaces the table, set by
    // fromSub() and fromRaw().
    protected ?\Hacklar\Sql $fromExpression = null;
    // Each compiled join, in order.
    protected vec<\Hacklar\Sql> $joins = vec[];
    // Each union's query, with whether it is UNION ALL.
    protected vec<(bool, \Hacklar\Sql)> $unions = vec[];
    protected vec<\Hacklar\Sql> $unionOrders = vec[];
    protected ?int $unionLimit = null;
    protected ?int $unionOffset = null;
    // The per-group row limit and its partition column, set by groupLimit().
    protected ?(int, string) $groupLimit = null;

    public function __construct(protected \Hacklar\Executor $db) {}

    // The connection's query grammar, or the dialect's when the builder
    // runs on a transaction or scope.
    public function getGrammar(): \Illuminate\Database\Query\Grammars\Grammar {
        $db = $this->db;
        if ($db is \Illuminate\Database\Connection)
            return $db->getQueryGrammar();
        if ($db is \Hacklar\ReadWriteConnection)
            return $db->writer()->getQueryGrammar();
        return Grammars\Grammar::for($db->dialect());
    }

    // The where clauses as one condition, or null when there are none, so
    // a relation can apply another query's constraints to a table it
    // selects from, as Laravel merges a query's wheres.
    public function getWhereCondition(): ?\Hacklar\Sql {
        return C\is_empty($this->clauses) && C\is_empty($this->disjuncts)
            ? null
            : $this->predicate();
    }

    protected function predicate(): \Hacklar\Sql {
        return \Hacklar\Sql::allOf($this->conditions());
    }

    // The where clauses as AND-joined terms, with OR alternatives grouped
    // the way SQL precedence reads "a and b or c".
    protected function conditions(): vec<\Hacklar\Sql> {
        if (C\is_empty($this->disjuncts)) return $this->clauses;
        $alternatives = $this->disjuncts;
        $alternatives[] = \Hacklar\Sql::allOf($this->clauses)->parens();
        return vec[\Hacklar\Sql::anyOf($alternatives)];
    }

    // Replaces the where clauses with one AND-joined vec of terms.
    protected function setConditions(vec<\Hacklar\Sql> $conditions): void {
        $this->clauses = $conditions;
        $this->disjuncts = vec[];
        $this->openedWithOr = false;
    }

    protected function fromWhere(): \Hacklar\Sql {
        return $this->fromPredicate($this->predicate());
    }

    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $scope,
    ): Awaitable<T> {
        $db = $this->db;
        return $db is \Hacklar\SavepointExecutor
            ? $db->withSavepointIfNeeded($scope)
            : $scope();
    }

    public function useWritePdo(): this {
        $this->useWritePdo = true;
        return $this;
    }

    protected function read(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        return \Hacklar\ReadWriteConnection::read(
            $this->db,
            $sql,
            $this->useWritePdo,
        );
    }

    protected function condition(\Hacklar\Sql $clause): this {
        $next = $this;
        $next->clauses[] = $clause;
        return $next;
    }

    public function where<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            $this->compareColumn($this->name($column), $operator, $value),
        );
    }

    public function whereRaw(\Hacklar\Sql $sql): this {
        return $this->condition($this->getGrammar()->whereRaw($sql));
    }

    // Laravel's whereBetween(): the two bounds are a (low, high) tuple.
    public function whereBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
        string $boolean = 'and',
        bool $not = false,
    ): this {
        list($low, $high) = $values;
        invariant(
            $low is nonnull && $high is nonnull,
            'BETWEEN needs two bounds',
        );
        $clause = $this->getGrammar()->whereBetween(
            $this->field($column),
            \Hacklar\Sql::value(\Hacklar\Value::scalar($low)),
            \Hacklar\Sql::value(\Hacklar\Value::scalar($high)),
            $not,
        );
        return $boolean === 'or'
            ? $this->alternative(\Hacklar\Sql::allOf(vec[$clause])->parens())
            : $this->condition($clause);
    }

    public function whereLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
        bool $caseSensitive = false,
    ): this {
        return $this->condition(
            $this->likeClause($column, $value, $caseSensitive, false),
        );
    }

    private function likeClause<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $pattern,
        bool $caseSensitive,
        bool $not,
    ): \Hacklar\Sql {
        $grammar = $this->getGrammar();
        if ($grammar is Grammars\SQLiteGrammar)
            $pattern =
                $grammar->prepareWhereLikeBinding($pattern, $caseSensitive);
        return $grammar->whereLike(
            $this->field($key),
            \Hacklar\Sql::value($pattern),
            $not,
            $caseSensitive,
        );
    }

    protected function document<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Sql {
        return \Hacklar\Sql::column(
            $this->tableName(),
            $this->column($key)->name(),
        );
    }

    public function whereJsonEq<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        \Hacklar\JsonScalar $expected,
    ): this {
        return $this->condition(
            $this->getGrammar()
                ->compileJsonEquals($this->document($key), $path, $expected),
        );
    }

    // Laravel's where('column->path', $operator, $value): the path is a
    // vec of property names and array indexes.
    public function whereJsonPath<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        \Hacklar\JsonScalar $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            $this->getGrammar()->compileJsonComparison(
                $this->document($key),
                $path,
                $operator,
                $value,
            ),
        );
    }

    // Laravel's whereNull('column->path'): the path is missing or null.
    public function whereJsonNull<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
    ): this {
        return $this->condition(
            $this->getGrammar()->compileJsonNull($this->document($key), $path),
        );
    }

    // Laravel's whereNotNull('column->path').
    public function whereJsonNotNull<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
    ): this {
        return $this->condition(
            $this->getGrammar()
                ->compileJsonNull($this->document($key), $path, false),
        );
    }

    public function whereJsonIn<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        $document = $this->document($key);
        $grammar = $this->getGrammar();
        return $this->condition(\Hacklar\Sql::anyOf(
            \HH\Lib\Vec\map(
                $values,
                $value ==>
                    $grammar->compileJsonEquals($document, $path, $value),
            ),
        ));
    }

    public function whereJsonContains<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $present = true,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereJsonContains(
                $this->document($column),
                $path,
                $values,
                !$present,
            ),
        );
    }

    public function whereJsonOverlaps<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $present = true,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereJsonOverlaps(
                $this->document($column),
                $path,
                $values,
                !$present,
            ),
        );
    }

    public function orWhereJsonOverlaps<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonOverlaps($column, $path, $values),
        );
    }

    public function whereJsonDoesntOverlap<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->whereJsonOverlaps($column, $path, $values, false);
    }

    public function orWhereJsonDoesntOverlap<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonDoesntOverlap($column, $path, $values),
        );
    }

    // MySQL MATCH ... AGAINST over FULLTEXT-indexed columns, given as enum
    // class members so columns of any text type can be listed together.
    // Laravel's options array is a FullTextOptions shape: 'mode' =>
    // 'boolean' searches in boolean mode and 'expanded' => true adds query
    // expansion.
    public function whereFullText(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        string $value,
        FullTextOptions $options = shape(),
        string $boolean = 'and',
    ): this {
        if ($boolean === 'or')
            return $this->orGroup(
                $q ==> $q->whereFullText($columns, $value, $options),
            );
        invariant(!C\is_empty($columns), 'Full text search needs columns');
        $names = Vec\map(
            $columns,
            $column ==>
                \Hacklar\Sql::column($this->tableName(), $column->name()),
        );
        $booleanMode = ($options['mode'] ?? null) === 'boolean';
        return $this->condition(
            $this->getGrammar()->whereFullText(
                $names,
                $value,
                $booleanMode,
                !$booleanMode && ($options['expanded'] ?? false),
            ),
        );
    }

    public function orWhereFullText(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        string $value,
        FullTextOptions $options = shape(),
    ): this {
        return $this->whereFullText($columns, $value, $options, 'or');
    }

    // MySQL's case- and padding-sensitive "= binary" comparison.
    public function whereBinary<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
    ): this {
        return
            $this->condition($this->binaryComparison($column, $value, false));
    }

    public function orWhereBinary<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
    ): this {
        return
            $this->alternative($this->binaryComparison($column, $value, false));
    }

    public function whereNotBinary<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
    ): this {
        return $this->condition($this->binaryComparison($column, $value, true));
    }

    public function orWhereNotBinary<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
    ): this {
        return
            $this->alternative($this->binaryComparison($column, $value, true));
    }

    private function binaryComparison<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $value,
        bool $not,
    ): \Hacklar\Sql {
        return $this->getGrammar()->whereBinary(
            \Hacklar\Sql::identifier($this->column($key)->name()),
            $value,
            $not,
        );
    }

    // Compares a row of columns with a row of values, as "(a, b) > (?, ?)".
    public function whereRowValues(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        \Hacklar\Comparison $operator,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->condition($this->rowValues($columns, $operator, $values));
    }

    public function orWhereRowValues(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        \Hacklar\Comparison $operator,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return
            $this->alternative($this->rowValues($columns, $operator, $values));
    }

    private function rowValues(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        \Hacklar\Comparison $operator,
        vec<\HackCompat\Scalar> $values,
    ): \Hacklar\Sql {
        if (C\count($columns) !== C\count($values))
            throw new \InvalidArgumentException(
                'The number of columns must match the number of values',
            );
        return $this->getGrammar()->whereRowValues(
            Vec\map(
                $columns,
                $column ==> \Hacklar\Sql::identifier($column->name()),
            ),
            $operator,
            $values,
        );
    }

    public function whereJsonLength<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        \Hacklar\Comparison $comparison,
        int $length,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereJsonLength(
                $this->document($column),
                $path,
                $comparison,
                $length,
            ),
        );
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

    public function whereIn<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->condition($this->inValues($this->name($column), $values));
    }

    protected function whereInSubquery<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Sql $query,
    ): this {
        return $this->condition(
            \Hacklar\Sql::identifier($this->column($key)->name())
                ->then(\Hacklar\Sql::raw(' IN '))
                ->then($query->parens()),
        );
    }

    // Laravel's where() with a subquery value: "column operator (select)".
    public function whereSub<T, TOther>(
        Label<TFields, \Hacklar\Column<T>> $column,
        \Hacklar\Comparison $operator,
        Builder<TOther> $callback,
        string $boolean,
    ): this {
        $clause = $this->getGrammar()
            ->whereSub($this->field($column), $operator, $callback->toSql());
        return $boolean === 'or'
            ? $this->alternative($clause)
            : $this->condition($clause);
    }

    public function anyOf(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
    ): this {
        return $this->condition(\Hacklar\Sql::anyOf($this->grouped($group)));
    }

    protected function allOf(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
    ): this {
        return $this->condition(\Hacklar\Sql::allOf($this->grouped($group)));
    }

    protected function negate(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
    ): this {
        return $this->condition(
            \Hacklar\Sql::raw('NOT COALESCE(')
                ->then(\Hacklar\Sql::allOf($this->grouped($group)))
                ->then(\Hacklar\Sql::raw(', 0)')),
        );
    }

    protected function grouped(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
    ): vec<\Hacklar\Sql> {
        return $group($this->forNestedWhere())->conditions();
    }

    // A copy without where clauses, for a nested group of conditions; it
    // keeps the table, alias and joins that qualify its columns.
    public function forNestedWhere(): this {
        $empty = clone $this;
        $empty->setConditions(vec[]);
        return $empty;
    }

    // Adds another query's where clauses as one parenthesized group.
    public function addNestedWhereQuery(
        Builder<TFields> $query,
        string $boolean = 'and',
    ): this {
        $conditions = $query->conditions();
        if (C\is_empty($conditions)) return $this;
        $clause = $this->getGrammar()
            ->whereNested(\Hacklar\Sql::allOf($conditions));
        return $boolean === 'or'
            ? $this->alternative($clause)
            : $this->condition($clause);
    }

    // Adds another query's HAVING terms as one parenthesized group.
    public function addNestedHavingQuery(
        Builder<TFields> $query,
        string $boolean = 'and',
    ): this {
        $havings = $query->havingClause();
        if ($havings is null) return $this;
        return $this->addHaving(
            $boolean === 'or',
            $this->getGrammar()->compileNestedHavings($havings),
        );
    }

    // Adds an [OR] [NOT] EXISTS clause over the query.
    public function addWhereExistsQuery<TOther>(
        Builder<TOther> $query,
        string $boolean = 'and',
        bool $not = false,
    ): this {
        $grammar = $this->getGrammar();
        $clause = $not
            ? $grammar->whereNotExists($query->toSql())
            : $grammar->whereExists($query->toSql());
        return $boolean === 'or'
            ? $this->alternative($clause)
            : $this->condition($clause);
    }

    // Laravel's newQuery() builds an empty builder on the same connection.
    // Builders here are typed by table, so this is a copy of the query
    // with every query part reset.
    public function newQuery(): this {
        return $this->cloneWithout(vec[
            'columns',
            'distinct',
            'from',
            'joins',
            'wheres',
            'groups',
            'havings',
            'orders',
            'limit',
            'offset',
            'unions',
            'unionOrders',
            'unionLimit',
            'unionOffset',
            'lock',
        ]);
    }

    // A copy with the named parts reset, as Laravel's cloneWithout():
    // columns, distinct, from, joins, wheres, groups, havings, orders,
    // limit, offset, unions, unionOrders, unionLimit, unionOffset, lock.
    public function cloneWithout(vec<string> $properties): this {
        $clone = $this->clone();
        foreach ($properties as $property) {
            switch ($property) {
                case 'columns':
                    $clone->columns = null;
                    break;
                case 'distinct':
                    $clone->distinct = false;
                    $clone->distinctColumns = vec[];
                    break;
                case 'from':
                    $clone->alias = null;
                    $clone->fromExpression = null;
                    break;
                case 'joins':
                    $clone->joins = vec[];
                    break;
                case 'wheres':
                    $clone->setConditions(vec[]);
                    break;
                case 'groups':
                    $clone->groups = vec[];
                    break;
                case 'havings':
                    $clone->havings = vec[];
                    break;
                case 'orders':
                    $clone->orders = dict[];
                    $clone->orderExpressions = dict[];
                    $clone->rawOrders = vec[];
                    break;
                case 'limit':
                    $clone->take = null;
                    break;
                case 'offset':
                    $clone->skip = null;
                    break;
                case 'unions':
                    $clone->unions = vec[];
                    break;
                case 'unionOrders':
                    $clone->unionOrders = vec[];
                    break;
                case 'unionLimit':
                    $clone->unionLimit = null;
                    break;
                case 'unionOffset':
                    $clone->unionOffset = null;
                    break;
                case 'lock':
                    $clone->locking = false;
                    $clone->sharedLocking = false;
                    break;
                default:
                    throw new \InvalidArgumentException(
                        'Unknown query property ['.$property.'].',
                    );
            }
        }
        return $clone;
    }

    // Every column the table's rows are read with.
    public function getColumns(): vec<string> {
        return static::FIELDS;
    }

    // The key chunkById() and lazyById() page by when none is given.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function defaultKeyName(): string {
        return 'id';
    }

    // Laravel embeds a string with the AI SDK first; the vector is given
    // as its floats here.
    protected function ensureConnectionSupportsVectors(): void {
        if (!$this->getGrammar()->supportsVectorDistance())
            throw new \RuntimeException(
                'Vector distance queries are only supported by Postgres and MariaDB.',
            );
    }

    private function vectorDistance<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<float> $vector,
    ): \Hacklar\Sql {
        $this->ensureConnectionSupportsVectors();
        return $this->getGrammar()->compileVectorDistanceExpression(
            $this->field($column),
            \Hacklar\Sql::value(\json_encode($vector) as string),
        );
    }

    // Selects the column's cosine distance from the vector, as
    // "<column>_distance" unless named.
    public function selectVectorDistance<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<float> $vector,
        ?string $as = null,
    ): this {
        $distance = $this->vectorDistance($column, $vector);
        return $this->selectRaw(
            $distance->then(\Hacklar\Sql::raw(' AS '))
                ->then(
                    \Hacklar\Sql::identifier(
                        $as ?? $this->name($column).'_distance',
                    ),
                ),
        );
    }

    public function whereVectorDistanceLessThan<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<float> $vector,
        float $maxDistance,
        string $boolean = 'and',
    ): this {
        $clause = $this->vectorDistance($column, $vector)
            ->then(\Hacklar\Sql::raw(' <= '))
            ->then(\Hacklar\Sql::value($maxDistance));
        return $boolean === 'or'
            ? $this->alternative($clause)
            : $this->condition($clause);
    }

    public function orWhereVectorDistanceLessThan<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<float> $vector,
        float $maxDistance,
    ): this {
        return $this->whereVectorDistanceLessThan(
            $column,
            $vector,
            $maxDistance,
            'or',
        );
    }

    // Rows within 1 - $minSimilarity cosine distance, nearest first unless
    // $order is false.
    public function whereVectorSimilarTo<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<float> $vector,
        float $minSimilarity = 0.6,
        bool $order = true,
    ): this {
        $this->whereVectorDistanceLessThan(
            $column,
            $vector,
            1 - $minSimilarity,
        );
        return $order ? $this->orderByVectorDistance($column, $vector) : $this;
    }

    public function orderByVectorDistance<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<float> $vector,
    ): this {
        return $this->orderByRaw(
            $this->vectorDistance($column, $vector)
                ->then(\Hacklar\Sql::raw(' ASC')),
        );
    }

    // Whether the first clause since the conditions were last cleared was
    // an OR alternative, for scopes that open with orWhere().
    protected bool $openedWithOr = false;

    protected function alternative(\Hacklar\Sql $clause): this {
        if (C\is_empty($this->clauses)) {
            if (C\is_empty($this->disjuncts)) $this->openedWithOr = true;
            return $this->condition($clause);
        }
        $this->disjuncts[] = \Hacklar\Sql::allOf($this->clauses)->parens();
        $this->clauses = vec[$clause];
        return $this;
    }

    // Adds the group's clauses as one alternative: "... or (group)".
    protected function orGroup(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
    ): this {
        $clauses = $this->grouped($group);
        return C\is_empty($clauses)
            ? $this
            : $this->alternative(\Hacklar\Sql::allOf($clauses)->parens());
    }

    public function orderBy<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        \Hacklar\Direction $direction = \Hacklar\Direction::ASC,
    ): this {
        $next = $this;
        $name = $this->column($column)->name();
        if (!C\is_empty($this->unions)) {
            $next->unionOrders[] = \Hacklar\Sql::identifier($name)
                ->then(self::directionSql($direction));
            return $next;
        }
        $next->orders[$name] = $direction;
        return $next;
    }

    private static function directionSql(
        \Hacklar\Direction $direction,
    ): \Hacklar\Sql {
        return $direction === \Hacklar\Direction::ASC
            ? \Hacklar\Sql::raw(' ASC')
            : \Hacklar\Sql::raw(' DESC');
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

    // Like Laravel, null removes the limit and a negative value is ignored.
    public function limit(?int $value): this {
        if ($value is nonnull && $value < 0) return $this;
        if (!C\is_empty($this->unions)) {
            $this->unionLimit = $value;
        } else {
            $this->take = $value;
        }
        return $this;
    }

    public function lockForUpdate(): this {
        // SQLite has no row locks; Laravel's SQLite grammar compiles none.
        if ($this->db->dialect() === \Hacklar\Dialect::SQLITE) return $this;
        invariant(
            $this->db is \Hacklar\Transaction &&
                $this->db->dialect() === \Hacklar\Dialect::MYSQL,
            'FOR UPDATE requires a MySQL transaction',
        );
        $next = $this;
        $next->locking = true;
        return $next;
    }

    // The full SELECT of the given columns with this query's clauses, any
    // group limit and any unions.
    protected function selectSql(\Hacklar\Sql $columns): \Hacklar\Sql {
        $grammar = $this->getGrammar();
        $components = shape(
            'columns' => $columns,
            'distinct' => $this->distinct,
            'from' => $this->fromWhere(),
            'groups' => $this->groups,
            'havings' => $this->havingClause(),
            'orders' => $this->orderTerms(),
            'limit' => $this->take,
            'offset' => $this->skip ?? 0,
            'lock' =>
                $this->locking ? true : ($this->sharedLocking ? false : null),
            'timeout' => $this->timeout,
        );
        $groupLimit = $this->groupLimit;
        $sql = $groupLimit is null
            ? $grammar->compileSelect($components)
            : $grammar->compileGroupLimit(
                $components,
                $this->columnSql($groupLimit[1]),
                $groupLimit[0],
            );
        if (C\is_empty($this->unions)) return $sql;
        return $grammar->compileUnions(
            $sql,
            $this->unions,
            $this->unionOrders,
            $this->unionLimit,
            $this->unionOffset,
        );
    }

    protected function orderSql(): \Hacklar\Sql {
        return \Hacklar\Sql::join($this->orderTerms(), \Hacklar\Sql::raw(', '));
    }

    // Each ORDER BY term, in order.
    private function orderTerms(): vec<\Hacklar\Sql> {
        $orders = vec[];
        foreach ($this->orders as $column => $direction)
            $orders[] = tuple(
                $this->orderExpressions[$column] ?? $this->columnSql($column),
                $direction,
            );
        foreach ($this->rawOrders as $order)
            $orders[] = tuple($order, null);
        return $this->getGrammar()->compileOrdersToArray($orders);
    }

    protected function fromPredicate(\Hacklar\Sql $predicate): \Hacklar\Sql {
        $grammar = $this->getGrammar();
        $expression = $this->fromExpression;
        $alias = $this->alias;
        if ($expression is nonnull) {
            $from = $grammar->compileFromExpression($expression);
        } else if ($alias is nonnull) {
            $from = $grammar->compileFromExpression(
                $grammar->compileTableAlias(static::TABLE, $alias),
            );
        } else {
            $from = $grammar->compileFrom(static::TABLE);
        }
        return $from->then($grammar->compileIndexHint($this->indexHint))
            ->then($grammar->compileJoins($this->joins))
            ->then($grammar->compileWheres($predicate));
    }

    public async function count(): Awaitable<int> {
        $builder = $this->applyBeforeQueryCallbacks();
        if (!C\is_empty($builder->unions))
            return \Hacklar\Value::integer(
                await $builder->aggregateExpression(
                    \Hacklar\Sql::raw('COUNT(*)'),
                ),
            );
        $counted = C\is_empty($builder->distinctColumns)
            ? \Hacklar\Sql::raw('COUNT(*)')
            : \Hacklar\Sql::raw('COUNT(DISTINCT ')
                ->then(\Hacklar\Sql::join(
                    Vec\map(
                        $builder->distinctColumns,
                        $name ==> $builder->columnSql($name),
                    ),
                    \Hacklar\Sql::raw(', '),
                ))
                ->then(\Hacklar\Sql::raw(')'));
        $r = await $builder->read(
            \Hacklar\Sql::raw('SELECT ')->then($counted)
                ->then(\Hacklar\Sql::raw(' AS n'))
                ->then($builder->fromWhere())
                ->then($builder->groupingSql()),
        );
        return \Hacklar\Value::integer($r['rows'][0]['n'] ?? null);
    }

    public async function countDistinct<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): Awaitable<int> {
        $field = \Hacklar\Sql::identifier($this->column($key)->name());
        $value = await $this->aggregateExpression(
            \Hacklar\Sql::raw('COUNT(DISTINCT ')->then($field)
                ->then(\Hacklar\Sql::raw(')')),
        );
        return \Hacklar\Value::integer($value);
    }

    public async function exists(): Awaitable<bool> {
        $builder = $this->applyBeforeQueryCallbacks();
        if ($builder->take === 0) return false;
        $result = await $builder->read(
            $builder->limit(1)
                ->selectSql(\Hacklar\Sql::raw('1')),
        );
        return !C\is_empty($result['rows']);
    }

    public async function sum<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<num> {
        $value = await $this->aggregateExpression(
            $this->aggregateField($column, \Hacklar\Sql::raw('SUM')),
        );
        return $value is null ? 0 : \Hacklar\Value::number($value);
    }

    public async function average<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<?float> {
        $value = await $this->aggregateExpression(
            $this->aggregateField($column, \Hacklar\Sql::raw('AVG')),
        );
        return $value is null ? null : \Hacklar\Value::decimalFloat($value);
    }

    public function min<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<?T> {
        return $this->extreme($column, \Hacklar\Sql::raw('MIN'));
    }

    public function max<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<?T> {
        return $this->extreme($column, \Hacklar\Sql::raw('MAX'));
    }

    protected async function extreme<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Sql $function,
    ): Awaitable<?T> {
        $value = await $this->aggregateExpression(
            $this->aggregateField($key, $function),
        );
        if ($value is null) return null;
        $column = $this->column($key);
        return $column->read(dict[$column->name() => $value]);
    }

    private function aggregateField<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Sql $function,
    ): \Hacklar\Sql {
        return $function->then($this->field($key)->parens());
    }

    // The first row's value of an aggregate expression; over the whole
    // union when the query has unions.
    private async function aggregateExpression(
        \Hacklar\Sql $expression,
    ): Awaitable<mixed> {
        $builder = $this->applyBeforeQueryCallbacks();
        if (!C\is_empty($builder->unions)) {
            $union = await $builder->read(
                $builder->getGrammar()
                    ->compileUnionAggregate($expression, $builder->toSql()),
            );
            return $union['rows'][0]['stat_value'] ?? null;
        }
        $result = await $builder->read(
            \Hacklar\Sql::raw('SELECT ')->then($expression)
                ->then(\Hacklar\Sql::raw(' AS stat_value'))
                ->then($builder->fromWhere())
                ->then($builder->groupingSql()),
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
        $builder = $this->applyBeforeQueryCallbacks();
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
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<vec<T>> {
        $definition = $this->column($column);
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->read(
            $builder->selectSql($builder->columnSql($definition->name())),
        );
        $values = vec[];
        foreach ($result['rows'] as $row)
            $values[] = $definition->read($row);
        return $values;
    }

    public function getConnection(): \Hacklar\Executor {
        return $this->db;
    }

    // Registers a callback that adjusts a copy of the query before it runs.
    public function beforeQuery((function(this): mixed) $callback): this {
        $this->beforeQueryCallbacks[] = $callback;
        return $this;
    }

    // Returns a copy with the before-query callbacks applied, leaving this
    // builder reusable.
    public function applyBeforeQueryCallbacks(): this {
        if (C\is_empty($this->beforeQueryCallbacks)) return $this;
        $builder = clone $this;
        $builder->beforeQueryCallbacks = vec[];
        foreach ($this->beforeQueryCallbacks as $callback)
            $callback($builder);
        return $builder;
    }

    public function toSql(): \Hacklar\Sql {
        $builder = $this->applyBeforeQueryCallbacks();
        return $builder->selectSql($builder->projection());
    }

    public function getBindings(): vec<\HackCompat\Scalar> {
        return $this->toSql()->bindings();
    }

    // Selects distinct rows. Given columns, count() and pagination totals
    // count their distinct values, as Laravel's distinct('column') does.
    public function distinct(
        Label<TFields, \Hacklar\NamedColumn> ...$columns
    ): this {
        $this->distinct = true;
        foreach ($columns as $column)
            $this->distinctColumns[] = $this->namedColumn($column)->name();
        return $this;
    }

    public function useIndex(string $index): this {
        $this->indexHint =
            new IndexHint(\HackCompat\Database\IndexHintType::USE, $index);
        return $this;
    }

    public function forceIndex(string $index): this {
        $this->indexHint =
            new IndexHint(\HackCompat\Database\IndexHintType::FORCE, $index);
        return $this;
    }

    public function ignoreIndex(string $index): this {
        $this->indexHint =
            new IndexHint(\HackCompat\Database\IndexHintType::IGNORE, $index);
        return $this;
    }

    // Seconds a MySQL read may run before the server stops it; null clears it.
    public function timeout(?int $seconds): this {
        if ($seconds is nonnull && $seconds <= 0)
            throw new \InvalidArgumentException(
                'Timeout must be greater than zero.',
            );
        $this->timeout = $seconds;
        return $this;
    }

    // Orders rows by the position of the column's value in $values.
    public function inOrderOf<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<T> $values,
    ): this {
        if (C\is_empty($values)) return $this;
        return $this->orderByRaw(
            $this->getGrammar()
                ->compileInOrderOf($this->field($column), $values),
        );
    }

    // true when rows exist, otherwise the callback's result.
    public async function existsOr<T super bool>(
        (function(): T) $callback,
    ): Awaitable<T> {
        return await $this->exists() ? true : $callback();
    }

    // true when no rows exist, otherwise the callback's result.
    public async function doesntExistOr<T super bool>(
        (function(): T) $callback,
    ): Awaitable<T> {
        return await $this->doesntExist() ? true : $callback();
    }

    public function groupBy(
        Label<TFields, \Hacklar\NamedColumn> ...$groups
    ): this {
        foreach ($groups as $group)
            $this->groups[] =
                $this->columnSql($this->namedColumn($group)->name());
        return $this;
    }

    public function groupByRaw(\Hacklar\Sql $sql): this {
        $this->groups[] = $sql;
        return $this;
    }

    public function having<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->addHaving(
            false,
            $this->havingComparison($column, $value, $operator),
        );
    }

    public function orHaving<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->addHaving(
            true,
            $this->havingComparison($column, $value, $operator),
        );
    }

    public function havingRaw(\Hacklar\Sql $sql): this {
        return $this->addHaving(false, $sql);
    }

    public function orHavingRaw(\Hacklar\Sql $sql): this {
        return $this->addHaving(true, $sql);
    }

    public function havingNull<T>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->addHaving(
            false,
            $this->getGrammar()->compileHavingNull($this->field($columns)),
        );
    }

    public function orHavingNull<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->addHaving(
            true,
            $this->getGrammar()->compileHavingNull($this->field($column)),
        );
    }

    public function havingNotNull<T>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->addHaving(
            false,
            $this->getGrammar()->compileHavingNotNull($this->field($columns)),
        );
    }

    public function orHavingNotNull<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->addHaving(
            true,
            $this->getGrammar()->compileHavingNotNull($this->field($column)),
        );
    }

    // Laravel's havingBetween(): the two bounds are a (low, high) tuple.
    public function havingBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
        string $boolean = 'and',
        bool $not = false,
    ): this {
        list($low, $high) = $values;
        invariant(
            $low is nonnull && $high is nonnull,
            'BETWEEN needs two bounds',
        );
        return $this->addHaving(
            $boolean === 'or',
            $this->getGrammar()->compileHavingBetween(
                $this->field($column),
                \Hacklar\Sql::value(\Hacklar\Value::scalar($low)),
                \Hacklar\Sql::value(\Hacklar\Value::scalar($high)),
                $not,
            ),
        );
    }

    public function orHavingBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
    ): this {
        return $this->havingBetween($column, $values, 'or');
    }

    public function havingNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
        string $boolean = 'and',
    ): this {
        return $this->havingBetween($column, $values, $boolean, true);
    }

    public function orHavingNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
    ): this {
        return $this->havingBetween($column, $values, 'or', true);
    }

    // Parenthesizes the HAVING terms the callback adds.
    public function havingNested(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $callback,
        string $boolean = 'and',
    ): this {
        $scratch = clone $this;
        $scratch->havings = vec[];
        $nested = $callback($scratch)->havingClause();
        if ($nested is null) return $this;
        return $this->addHaving(
            $boolean === 'or',
            $this->getGrammar()->compileNestedHavings($nested),
        );
    }

    private function addHaving(bool $or, \Hacklar\Sql $clause): this {
        $this->havings[] = tuple($or, $clause);
        return $this;
    }

    private function havingComparison<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
        \Hacklar\Comparison $operator,
    ): \Hacklar\Sql {
        $field = $this->field($key);
        $grammar = $this->getGrammar();
        if ($value is null && $operator === \Hacklar\Comparison::EQ)
            return $grammar->compileHavingNull($field);
        if ($value is null && $operator === \Hacklar\Comparison::NE)
            return $grammar->compileHavingNotNull($field);
        return $grammar->compileBasicHaving(
            $field,
            $operator,
            \Hacklar\Sql::value($value),
        );
    }

    private function havingClause(): ?\Hacklar\Sql {
        $grammar = $this->getGrammar();
        $sql = null;
        foreach ($this->havings as list($or, $clause)) {
            $sql = $sql is null
                ? $clause
                : $sql->then($grammar->compileHaving($or, $clause));
        }
        return $sql;
    }

    // The GROUP BY and HAVING clauses, or nothing.
    private function groupingSql(): \Hacklar\Sql {
        $grammar = $this->getGrammar();
        return $grammar->compileGroups($this->groups)
            ->then($grammar->compileHavings($this->havingClause()));
    }

    private function name<T>(Label<TFields, \Hacklar\Column<T>> $key): string {
        return $this->column($key)->name();
    }

    private function field<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Sql {
        return $this->columnSql($this->name($key));
    }

    public function orWhere<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->where($column, $value, $operator));
    }

    public function orWhereRaw(\Hacklar\Sql $sql): this {
        return $this->alternative($sql->parens());
    }

    public function whereNested(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $callback,
    ): this {
        return $this->allOf($callback);
    }

    // Rows where the group's clauses do not all hold; NULL comparisons count
    // as not holding.
    public function whereNot(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $column,
    ): this {
        return $this->negate($column);
    }

    public function orWhereNot(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $column,
    ): this {
        return $this->orGroup($q ==> $q->negate($column));
    }

    public function whereNull<T>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereNull($this->field($columns)),
        );
    }

    public function orWhereNull<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->orGroup($q ==> $q->whereNull($column));
    }

    public function whereNotNull<T>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereNotNull($this->field($columns)),
        );
    }

    public function orWhereNotNull<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->orGroup($q ==> $q->whereNotNull($column));
    }

    public function orWhereIn<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->orGroup($q ==> $q->whereIn($column, $values));
    }

    // An empty list excludes nothing.
    public function whereNotIn<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereNotIn($this->field($column), $values),
        );
    }

    public function orWhereNotIn<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->orGroup($q ==> $q->whereNotIn($column, $values));
    }

    public function orWhereBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
    ): this {
        return $this->whereBetween($column, $values, 'or');
    }

    public function whereNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
        string $boolean = 'and',
    ): this {
        return $this->whereBetween($column, $values, $boolean, true);
    }

    public function orWhereNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (T, T) $values,
    ): this {
        return $this->whereBetween($column, $values, 'or', true);
    }

    // Laravel's whereBetweenColumns(): the bounds are a tuple of two
    // column labels.
    public function whereBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $values,
        string $boolean = 'and',
        bool $not = false,
    ): this {
        $clause = $this->getGrammar()->whereBetweenColumns(
            $this->field($column),
            $this->field($values[0]),
            $this->field($values[1]),
            $not,
        );
        return $boolean === 'or'
            ? $this->alternative(\Hacklar\Sql::allOf(vec[$clause])->parens())
            : $this->condition($clause);
    }

    public function orWhereBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $values,
    ): this {
        return $this->whereBetweenColumns($column, $values, 'or');
    }

    public function whereNotBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $values,
        string $boolean = 'and',
    ): this {
        return $this->whereBetweenColumns($column, $values, $boolean, true);
    }

    public function orWhereNotBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $values,
    ): this {
        return $this->whereBetweenColumns($column, $values, 'or', true);
    }

    // Laravel's whereValueBetween(): the bounds are a tuple of two column
    // labels.
    public function whereValueBetween<T as \HackCompat\Scalar>(
        T $value,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $columns,
        string $boolean = 'and',
        bool $not = false,
    ): this {
        $clause = $this->getGrammar()->whereValueBetween(
            \Hacklar\Sql::value($value),
            $this->field($columns[0]),
            $this->field($columns[1]),
            $not,
        );
        return $boolean === 'or'
            ? $this->alternative(\Hacklar\Sql::allOf(vec[$clause])->parens())
            : $this->condition($clause);
    }

    public function orWhereValueBetween<T as \HackCompat\Scalar>(
        T $value,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $columns,
    ): this {
        return $this->whereValueBetween($value, $columns, 'or');
    }

    public function whereValueNotBetween<T as \HackCompat\Scalar>(
        T $value,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $columns,
        string $boolean = 'and',
    ): this {
        return $this->whereValueBetween($value, $columns, $boolean, true);
    }

    public function orWhereValueNotBetween<T as \HackCompat\Scalar>(
        T $value,
        (Label<TFields, \Hacklar\Column<T>>, Label<TFields, \Hacklar\Column<T>>)
            $columns,
    ): this {
        return $this->whereValueBetween($value, $columns, 'or', true);
    }

    public function orWhereLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
        bool $caseSensitive = false,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereLike($column, $value, $caseSensitive),
        );
    }

    public function whereNotLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
        bool $caseSensitive = false,
    ): this {
        return $this->condition(
            $this->likeClause($column, $value, $caseSensitive, true),
        );
    }

    public function orWhereNotLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $value,
        bool $caseSensitive = false,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereNotLike($column, $value, $caseSensitive),
        );
    }

    public function whereColumn<T>(
        Label<TFields, \Hacklar\Column<T>> $first,
        Label<TFields, \Hacklar\Column<T>> $second,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereColumn(
                $this->field($first),
                $operator,
                $this->field($second),
            ),
        );
    }

    public function orWhereColumn<T>(
        Label<TFields, \Hacklar\Column<T>> $first,
        Label<TFields, \Hacklar\Column<T>> $second,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return
            $this->orGroup($q ==> $q->whereColumn($first, $second, $operator));
    }

    // Equality that treats two NULLs as equal.
    public function whereNullSafeEquals<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        T $value,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereNullSafeEquals(
                $this->field($column),
                \Hacklar\Sql::value($value),
            ),
        );
    }

    public function orWhereNullSafeEquals<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        T $value,
    ): this {
        return $this->orGroup($q ==> $q->whereNullSafeEquals($column, $value));
    }

    private function comparisons<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $keys,
        T $value,
        \Hacklar\Comparison $operator,
    ): vec<\Hacklar\Sql> {
        invariant(!C\is_empty($keys), 'Compare at least one column');
        $clauses = vec[];
        foreach ($keys as $key)
            $clauses[] =
                $this->compareColumn($this->name($key), $operator, $value);
        return $clauses;
    }

    // Any of the columns matches the value.
    public function whereAny<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $columns,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            \Hacklar\Sql::anyOf(
                $this->comparisons($columns, $value, $operator),
            ),
        );
    }

    public function orWhereAny<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $columns,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereAny($columns, $value, $operator));
    }

    // Every column matches the value.
    public function whereAll<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $columns,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            \Hacklar\Sql::allOf($this->comparisons($columns, $value, $operator))
                ->parens(),
        );
    }

    public function orWhereAll<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $columns,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereAll($columns, $value, $operator));
    }

    // None of the columns matches the value.
    public function whereNone<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $columns,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            \Hacklar\Sql::raw('NOT ')->then(
                \Hacklar\Sql::anyOf(
                    $this->comparisons($columns, $value, $operator),
                ),
            ),
        );
    }

    public function orWhereNone<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $columns,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return
            $this->orGroup($q ==> $q->whereNone($columns, $value, $operator));
    }

    public function whereExists<TOther>(Builder<TOther> $callback): this {
        return $this->condition(
            $this->getGrammar()->whereExists($callback->toSql()),
        );
    }

    public function orWhereExists<TOther>(Builder<TOther> $callback): this {
        return $this->orGroup($q ==> $q->whereExists($callback));
    }

    public function whereNotExists<TOther>(Builder<TOther> $callback): this {
        return $this->condition(
            $this->getGrammar()->whereNotExists($callback->toSql()),
        );
    }

    public function orWhereNotExists<TOther>(Builder<TOther> $callback): this {
        return $this->orGroup($q ==> $q->whereNotExists($callback));
    }

    private function compareDatePart<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \HackCompat\Database\DatePart $part,
        string $value,
        \Hacklar\Comparison $operator,
    ): this {
        $grammar = $this->getGrammar();
        $field = $this->field($key);
        $bound = \Hacklar\Sql::value($value);
        switch ($part) {
            case \HackCompat\Database\DatePart::Date:
                $clause = $grammar->whereDate($field, $operator, $bound);
                break;
            case \HackCompat\Database\DatePart::Time:
                $clause = $grammar->whereTime($field, $operator, $bound);
                break;
            case \HackCompat\Database\DatePart::Day:
                $clause = $grammar->whereDay($field, $operator, $bound);
                break;
            case \HackCompat\Database\DatePart::Month:
                $clause = $grammar->whereMonth($field, $operator, $bound);
                break;
            case \HackCompat\Database\DatePart::Year:
                $clause = $grammar->whereYear($field, $operator, $bound);
                break;
        }
        return $this->condition($clause);
    }

    private static function datePartValue(
        \HackCompat\Database\DatePart $part,
        string $value,
    ): string {
        return (
            $part === \HackCompat\Database\DatePart::Day ||
            $part === \HackCompat\Database\DatePart::Month
        ) &&
            Str\length($value) === 1
            ? '0'.$value
            : $value;
    }

    public function whereDate<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $date,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $column,
            \HackCompat\Database\DatePart::Date,
            $date,
            $operator,
        );
    }

    public function orWhereDate<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $date,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereDate($column, $date, $operator));
    }

    public function whereTime<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $time,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $column,
            \HackCompat\Database\DatePart::Time,
            $time,
            $operator,
        );
    }

    public function orWhereTime<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $time,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereTime($column, $time, $operator));
    }

    public function whereDay<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        int $day,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $column,
            \HackCompat\Database\DatePart::Day,
            self::datePartValue(
                \HackCompat\Database\DatePart::Day,
                (string)$day,
            ),
            $operator,
        );
    }

    public function orWhereDay<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        int $day,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereDay($column, $day, $operator));
    }

    public function whereMonth<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        int $month,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $column,
            \HackCompat\Database\DatePart::Month,
            self::datePartValue(
                \HackCompat\Database\DatePart::Month,
                (string)$month,
            ),
            $operator,
        );
    }

    public function orWhereMonth<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        int $month,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return
            $this->orGroup($q ==> $q->whereMonth($column, $month, $operator));
    }

    public function whereYear<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        int $year,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $column,
            \HackCompat\Database\DatePart::Year,
            (string)$year,
            $operator,
        );
    }

    public function orWhereYear<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        int $year,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereYear($column, $year, $operator));
    }

    public function orderByDesc<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->orderBy($column, \Hacklar\Direction::DESC);
    }

    public function orderByRaw(\Hacklar\Sql $sql): this {
        if (!C\is_empty($this->unions)) {
            $this->unionOrders[] = $sql;
            return $this;
        }
        $this->rawOrders[] = $sql;
        return $this;
    }

    public function latest<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->orderBy($column, \Hacklar\Direction::DESC);
    }

    public function oldest<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->orderBy($column, \Hacklar\Direction::ASC);
    }

    public function inRandomOrder(?int $seed = null): this {
        return $this->orderByRaw($this->getGrammar()->compileRandom($seed));
    }

    // Drops every order, then orders by the column when one is given.
    public function reorder<T>(
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        \Hacklar\Direction $direction = \Hacklar\Direction::ASC,
    ): this {
        $this->orders = dict[];
        $this->orderExpressions = dict[];
        $this->rawOrders = vec[];
        $this->unionOrders = vec[];
        return $column is null ? $this : $this->orderBy($column, $direction);
    }

    public function reorderDesc<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->reorder($column, \Hacklar\Direction::DESC);
    }

    public function take(?int $value): this {
        return $this->limit($value);
    }

    public function skip(int $value): this {
        return $this->offset($value);
    }

    // Like Laravel, a negative offset counts as zero.
    public function offset(int $value): this {
        $value = $value < 0 ? 0 : $value;
        if (!C\is_empty($this->unions)) {
            $this->unionOffset = $value;
        } else {
            $this->skip = $value;
        }
        return $this;
    }

    public function getLimit(): ?int {
        return $this->take;
    }

    public function getOffset(): ?int {
        return $this->skip;
    }

    public function forPage(int $page, int $perPage = 15): this {
        invariant($page >= 1 && $perPage >= 0, 'Invalid page');
        return $this->skip(($page - 1) * $perPage)->take($perPage);
    }

    public function forPageAfterId<T as arraykey>(
        int $perPage,
        ?T $lastId,
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        $page = $this->reorder($column)->take($perPage);
        return $lastId is null
            ? $page
            : $page->where($column, $lastId, \Hacklar\Comparison::GT);
    }

    public function forPageBeforeId<T as arraykey>(
        int $perPage,
        ?T $lastId,
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        $page = $this->reorderDesc($column)->take($perPage);
        return $lastId is null
            ? $page
            : $page->where($column, $lastId, \Hacklar\Comparison::LT);
    }

    // A shared lock on MySQL; SQLite locks the whole database instead.
    public function sharedLock(): this {
        $this->sharedLocking = true;
        return $this;
    }

    public function lock(bool $value = true): this {
        return $value ? $this->lockForUpdate() : $this->sharedLock();
    }

    public async function doesntExist(): Awaitable<bool> {
        return !(await $this->exists());
    }

    public function avg<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<?float> {
        return $this->average($column);
    }

    // The column's value on the first matching row.
    public async function value<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<?T> {
        $definition = $this->column($column);
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->read(
            (clone $builder)->take(1)
                ->selectSql($builder->columnSql($definition->name())),
        );
        $row = C\first($result['rows']);
        return $row is null ? null : $definition->read($row);
    }

    public function tap((function(this): mixed) $callback): this {
        $callback($this);
        return $this;
    }

    public function pipe<T>((function(this): T) $callback): T {
        return $callback($this);
    }

    public function clone(): this {
        return clone $this;
    }

    public function orWhereJsonContains<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonContains($column, $path, $values),
        );
    }

    public function whereJsonDoesntContain<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->whereJsonContains($column, $path, $values, false);
    }

    public function orWhereJsonDoesntContain<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonDoesntContain($column, $path, $values),
        );
    }

    public function whereJsonContainsKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        bool $not = false,
    ): this {
        return $this->condition(
            $this->getGrammar()
                ->whereJsonContainsKey($this->document($column), $path, $not),
        );
    }

    public function orWhereJsonContainsKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
    ): this {
        return $this->orGroup($q ==> $q->whereJsonContainsKey($column, $path));
    }

    public function whereJsonDoesntContainKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
    ): this {
        return $this->whereJsonContainsKey($column, $path, true);
    }

    public function orWhereJsonDoesntContainKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonDoesntContainKey($column, $path),
        );
    }

    public function orWhereJsonLength<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
        \Hacklar\Comparison $comparison,
        int $length,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonLength($column, $path, $comparison, $length),
        );
    }

    // The integers are inlined, as in Laravel.
    public function whereIntegerInRaw<T as ?int>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<int> $values,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereInRaw($this->field($column), $values),
        );
    }

    public function orWhereIntegerInRaw<T as ?int>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<int> $values,
    ): this {
        return $this->orGroup($q ==> $q->whereIntegerInRaw($column, $values));
    }

    public function whereIntegerNotInRaw<T as ?int>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<int> $values,
    ): this {
        return $this->condition(
            $this->getGrammar()->whereNotInRaw($this->field($column), $values),
        );
    }

    public function orWhereIntegerNotInRaw<T as ?int>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<int> $values,
    ): this {
        return
            $this->orGroup($q ==> $q->whereIntegerNotInRaw($column, $values));
    }

    // Joins the column's values; NULLs become empty strings.
    public async function implode<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $glue = '',
    ): Awaitable<string> {
        $parts = vec[];
        foreach (await $this->pluck($column) as $value)
            $parts[] = $value is null ? '' : (string)$value;
        return Str\join($parts, $glue);
    }

    // The column's value on the only matching row.
    public async function soleValue<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<T> {
        $definition = $this->column($column);
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->read(
            (clone $builder)->take(2)
                ->selectSql($builder->columnSql($definition->name())),
        );
        $count = C\count($result['rows']);
        if ($count === 0)
            throw new \Illuminate\Database\RecordsNotFoundException();
        if ($count > 1)
            throw
                new \Illuminate\Database\MultipleRecordsFoundException($count);
        return $definition->read($result['rows'][0]);
    }

    // The first row's value of a raw expression.
    public async function rawValue(\Hacklar\Sql $expression): Awaitable<mixed> {
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->read(
            (clone $builder)->take(1)
                ->selectSql(
                    $expression->then(\Hacklar\Sql::raw(' AS lara_raw')),
                ),
        );
        $row = C\first($result['rows']);
        return $row is null ? null : ($row['lara_raw'] ?? null);
    }

    // The query text with its bindings inlined, for logging and debugging.
    // Never execute it: run the query itself so values stay bound.
    // Writes the SQL and its bindings to standard output, for debugging.
    public function dump(mixed ...$args): this {
        $sql = $this->toSql();
        \var_dump($sql->text(), $sql->bindings(), ...$args);
        return $this;
    }

    public function dumpRawSql(): this {
        echo $this->toRawSql()."\n";
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public function dd(): noreturn {
        $this->dump();
        exit(1);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public function ddRawSql(): noreturn {
        $this->dumpRawSql();
        exit(1);
    }

    public function toRawSql(): string {
        $sql = $this->toSql();
        return $this->getGrammar()
            ->substituteBindingsIntoRawSql($sql->text(), $sql->bindings());
    }

    protected function isJoined(): bool {
        return !C\is_empty($this->joins);
    }

    // This query's table alias, or its table, which qualifies its columns.
    protected function tableName(): string {
        return $this->alias ?? static::TABLE;
    }

    // A column of this table, qualified once the query joins other tables.
    protected function columnSql(string $name): \Hacklar\Sql {
        return $this->isJoined()
            ? \Hacklar\Sql::column($this->tableName(), $name)
            : \Hacklar\Sql::identifier($name);
    }

    // The column qualified with this query's table or alias, or with $table
    // when given, for typed clauses that span tables such as joins.
    public function qualifiedColumn<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
        ?string $table = null,
    ): \Hacklar\Sql {
        return \Hacklar\Sql::column(
            $table ?? $this->tableName(),
            $this->column($column)->name(),
        );
    }

    // Laravel's prepareValueAndOperator: the value and operator of a where
    // clause, rejecting a null value with an operator other than = and <>.
    // Laravel also resolves its two-argument where(column, value) form;
    // typed where() calls take the operator as an argument with = as its
    // default, so there is nothing to resolve.
    public function prepareValueAndOperator<T>(
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): (T, \Hacklar\Comparison) {
        if ($this->invalidOperatorAndValue($operator, $value))
            throw new \InvalidArgumentException(
                'Illegal operator and value combination.',
            );
        return tuple($value, $operator);
    }

    // Laravel's invalidOperatorAndValue: a null value only compares with =
    // (IS NULL) and <> (IS NOT NULL).
    protected function invalidOperatorAndValue(
        \Hacklar\Comparison $operator,
        mixed $value,
    ): bool {
        return $value is null &&
            $operator !== \Hacklar\Comparison::EQ &&
            $operator !== \Hacklar\Comparison::NE;
    }

    // Laravel's clause and bitwise operator lists. Typed where() calls take
    // a \Hacklar\Comparison; these name the operators Laravel accepts as
    // strings, for invalidOperator() and isBitwiseOperator().
    const vec<string> OPERATORS = vec[
        '=',
        '<',
        '>',
        '<=',
        '>=',
        '<>',
        '!=',
        '<=>',
        'like',
        'like binary',
        'not like',
        'ilike',
        '&',
        '|',
        '^',
        '<<',
        '>>',
        '&~',
        'is',
        'is not',
        'rlike',
        'not rlike',
        'regexp',
        'not regexp',
        '~',
        '~*',
        '!~',
        '!~*',
        'similar to',
        'not similar to',
        'not ilike',
        '~~*',
        '!~~*',
    ];
    const vec<string> BITWISE_OPERATORS = vec['&', '|', '^', '<<', '>>', '&~'];

    // Laravel's invalidOperator: whether neither the builder nor the grammar
    // supports the operator.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function invalidOperator(string $operator): bool {
        $operator = Str\lowercase($operator);
        return !C\contains(static::OPERATORS, $operator) &&
            !C\contains($this->getGrammar()->getOperators(), $operator);
    }

    // Laravel's isBitwiseOperator.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isBitwiseOperator(string $operator): bool {
        $operator = Str\lowercase($operator);
        return C\contains(static::BITWISE_OPERATORS, $operator) ||
            C\contains($this->getGrammar()->getBitwiseOperators(), $operator);
    }

    // Laravel's isQueryable: whether the value is a query, such as a
    // subquery argument. Laravel also accepts relations and closures, which
    // the typed subquery parameters take as queries.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isQueryable(mixed $value): bool {
        return $value is Builder<_>;
    }

    // Laravel's forSubQuery: a new query for a subquery; a join clause's is
    // a new query of its parent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function forSubQuery(
    ): \Illuminate\Contracts\Database\Query\Builder {
        return $this->newQuery();
    }

    protected function compareColumn(
        string $name,
        \Hacklar\Comparison $operator,
        \HackCompat\Scalar $value,
    ): \Hacklar\Sql {
        list($value, $operator) =
            $this->prepareValueAndOperator($value, $operator);
        $grammar = $this->getGrammar();
        $field = $this->columnSql($name);
        if ($value is null && $operator === \Hacklar\Comparison::EQ)
            return $grammar->whereNull($field);
        if ($value is null && $operator === \Hacklar\Comparison::NE)
            return $grammar->whereNotNull($field);
        return $grammar->whereBasic(
            $field,
            $operator,
            \Hacklar\Sql::value($value),
        );
    }

    private function inValues(
        string $name,
        vec<\HackCompat\Scalar> $values,
    ): \Hacklar\Sql {
        return $this->getGrammar()->whereIn($this->columnSql($name), $values);
    }

    // The SELECT list: the selected columns, or every column of the table.
    protected function projection(): \Hacklar\Sql {
        $columns = $this->columns;
        if ($columns is null) return $this->allColumns();
        return \Hacklar\Sql::join(
            Vec\map(
                $columns,
                $column ==> $column['expression'] ??
                    $this->columnSql($column['column'] ?? ''),
            ),
            \Hacklar\Sql::raw(', '),
        );
    }

    private function allColumns(): \Hacklar\Sql {
        return \Hacklar\Sql::join(
            Vec\map(static::FIELDS, $name ==> $this->columnSql($name)),
            \Hacklar\Sql::raw(', '),
        );
    }

    // Selects these columns of the table; no columns selects them all.
    public function select(
        Label<TFields, \Hacklar\NamedColumn> ...$columns
    ): this {
        $this->columns = null;
        foreach ($columns as $column)
            $this->addColumn(
                shape('column' => $this->namedColumn($column)->name()),
            );
        return $this;
    }

    // Adds columns to the selection, skipping ones already selected.
    public function addSelect(
        Label<TFields, \Hacklar\NamedColumn> ...$column
    ): this {
        foreach ($column as $name)
            $this->addColumn(
                shape('column' => $this->namedColumn($name)->name()),
            );
        return $this;
    }

    // Adds a raw expression to the selection; its bindings travel with it.
    public function selectRaw(\Hacklar\Sql $expression): this {
        return $this->addColumn(shape('expression' => $expression));
    }

    // Adds "(subquery) AS alias" to the selection.
    public function selectSub<TOther>(
        Builder<TOther> $query,
        string $as,
    ): this {
        return $this->selectRaw(
            $this->getGrammar()->compileSubquery($query->toSql(), $as),
        );
    }

    // Adds "(expression) AS alias" to the selection.
    public function selectExpression(
        \Illuminate\Contracts\Database\Query\Expression $expression,
        string $as,
    ): this {
        $grammar = $this->getGrammar();
        return $this->selectRaw(
            $grammar->compileSubquery($expression->getValue($grammar), $as),
        );
    }

    private function addColumn(SelectColumn $column): this {
        $columns = $this->columns ?? vec[];
        if (!C\contains($columns, $column)) $columns[] = $column;
        $this->columns = $columns;
        return $this;
    }

    // Laravel's from($table, $as): the table is the query's own, so this
    // only sets its alias, or removes it with null. A query given as the
    // table goes to fromSub().
    public function from(?string $as = null): this {
        $this->alias = $as;
        $this->fromExpression = null;
        return $this;
    }

    // Selects from "(subquery) AS alias"; this query's labels then name the
    // subquery's columns.
    public function fromSub<TOther>(Builder<TOther> $query, string $as): this {
        $this->fromExpression =
            $this->getGrammar()->compileSubquery($query->toSql(), $as);
        $this->alias = $as;
        return $this;
    }

    public function fromRaw(\Hacklar\Sql $expression): this {
        $this->fromExpression = $expression;
        $this->alias = null;
        return $this;
    }

    // A raw expression for selectExpression() and other typed APIs.
    public function raw(\Hacklar\Sql $value): Expression {
        return new Expression($value);
    }

    // Joins the table of $table's query, under its from() alias if any; the
    // callback adds the ON conditions. Laravel also takes the table name
    // and one condition as strings. The joined query's own clauses are not
    // used: join a filtered query with joinSub().
    public function join<TJoined>(
        Builder<TJoined> $table,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
        string $type = 'inner',
    ): this {
        $join = $this->newJoinClause(
            $this,
            $type,
            $table->joinedTable(),
            $table,
            $table->tableName(),
        );
        $first($join);
        $this->joins[] = $this->getGrammar()->compileJoin($join);
        return $this;
    }

    // Joins where a column of the joined table compares with a value.
    public function joinWhere<TJoined, T as \HackCompat\Scalar>(
        Builder<TJoined> $table,
        Label<TJoined, \Hacklar\Column<T>> $first,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
        string $type = 'inner',
    ): this {
        return $this->join(
            $table,
            $join ==> {
                $join->where($first, $value, $operator);
            },
            $type,
        );
    }

    // Joins "(subquery) AS alias"; the callback's joined labels name the
    // subquery's columns.
    public function joinSub<TJoined>(
        Builder<TJoined> $query,
        string $as,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
        string $type = 'inner',
    ): this {
        $join = $this->newJoinClause(
            $this,
            $type,
            $this->getGrammar()->compileSubquery($query->toSql(), $as),
            $query,
            $as,
        );
        $first($join);
        $this->joins[] = $this->getGrammar()->compileJoin($join);
        return $this;
    }

    // Joins a correlated "(subquery) AS alias" with LATERAL, on MySQL.
    public function joinLateral<TJoined>(
        Builder<TJoined> $query,
        string $as,
        string $type = 'inner',
    ): this {
        $join = $this->newJoinLateralClause(
            $this,
            $type,
            $this->getGrammar()->compileSubquery($query->toSql(), $as),
            $query,
            $as,
        );
        $this->joins[] = $this->getGrammar()->compileJoin($join);
        return $this;
    }

    public function leftJoinLateral<TJoined>(
        Builder<TJoined> $query,
        string $as,
    ): this {
        return $this->joinLateral($query, $as, 'left');
    }

    public function leftJoin<TJoined>(
        Builder<TJoined> $table,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
    ): this {
        return $this->join($table, $first, 'left');
    }

    public function leftJoinWhere<TJoined, T as \HackCompat\Scalar>(
        Builder<TJoined> $table,
        Label<TJoined, \Hacklar\Column<T>> $first,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->joinWhere($table, $first, $value, $operator, 'left');
    }

    public function leftJoinSub<TJoined>(
        Builder<TJoined> $query,
        string $as,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
    ): this {
        return $this->joinSub($query, $as, $first, 'left');
    }

    public function rightJoin<TJoined>(
        Builder<TJoined> $table,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
    ): this {
        return $this->join($table, $first, 'right');
    }

    public function rightJoinWhere<TJoined, T as \HackCompat\Scalar>(
        Builder<TJoined> $table,
        Label<TJoined, \Hacklar\Column<T>> $first,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->joinWhere($table, $first, $value, $operator, 'right');
    }

    public function rightJoinSub<TJoined>(
        Builder<TJoined> $query,
        string $as,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
    ): this {
        return $this->joinSub($query, $as, $first, 'right');
    }

    // A cross join, or an inner join with conditions when given a callback,
    // as Laravel's crossJoin() with a first column does.
    public function crossJoin<TJoined>(
        Builder<TJoined> $table,
        ?(function(JoinClause<TFields, TJoined>): mixed) $first = null,
    ): this {
        if ($first is nonnull) return $this->join($table, $first, 'cross');
        $this->joins[] = $this->getGrammar()->compileJoin(
            $this->newJoinClause(
                $this,
                'cross',
                $table->joinedTable(),
                $table,
                $table->tableName(),
            ),
        );
        return $this;
    }

    public function crossJoinSub<TJoined>(
        Builder<TJoined> $query,
        string $as,
    ): this {
        $grammar = $this->getGrammar();
        $this->joins[] = $grammar->compileJoin(
            $this->newJoinClause(
                $this,
                'cross',
                $grammar->compileSubquery($query->toSql(), $as),
                $query,
                $as,
            ),
        );
        return $this;
    }

    // MySQL's STRAIGHT_JOIN, which joins the tables in the written order.
    public function straightJoin<TJoined>(
        Builder<TJoined> $table,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
    ): this {
        return $this->join($table, $first, 'straight_join');
    }

    public function straightJoinWhere<TJoined, T as \HackCompat\Scalar>(
        Builder<TJoined> $table,
        Label<TJoined, \Hacklar\Column<T>> $first,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->joinWhere(
            $table,
            $first,
            $value,
            $operator,
            'straight_join',
        );
    }

    public function straightJoinSub<TJoined>(
        Builder<TJoined> $query,
        string $as,
        (function(JoinClause<TFields, TJoined>): mixed) $first,
    ): this {
        return $this->joinSub($query, $as, $first, 'straight_join');
    }

    protected function newJoinClause<TJoined>(
        Builder<TFields> $parentQuery,
        string $type,
        \Hacklar\Sql $table,
        Builder<TJoined> $joined,
        string $joinedName,
    ): JoinClause<TFields, TJoined> {
        return
            new JoinClause($parentQuery, $type, $table, $joined, $joinedName);
    }

    protected function newJoinLateralClause<TJoined>(
        Builder<TFields> $parentQuery,
        string $type,
        \Hacklar\Sql $table,
        Builder<TJoined> $joined,
        string $joinedName,
    ): JoinLateralClause<TFields, TJoined> {
        return new JoinLateralClause(
            $parentQuery,
            $type,
            $table,
            $joined,
            $joinedName,
        );
    }

    // This query's table reference for another query's join.
    private function joinedTable(): \Hacklar\Sql {
        return
            $this->getGrammar()->compileTableAlias(static::TABLE, $this->alias);
    }

    // Appends the query's rows with UNION, or UNION ALL when $all is true.
    public function union<TOther>(
        Builder<TOther> $query,
        bool $all = false,
    ): this {
        $this->unions[] = tuple($all, $query->toSql());
        return $this;
    }

    public function unionAll<TOther>(Builder<TOther> $query): this {
        return $this->union($query, true);
    }

    // The first row's value of an aggregate over the columns, or over every
    // row when none are given.
    public function aggregate(
        \HackCompat\Database\Aggregate $function,
        Label<TFields, \Hacklar\NamedColumn> ...$columns
    ): Awaitable<mixed> {
        switch ($function) {
            case \HackCompat\Database\Aggregate::Count:
                $sql = \Hacklar\Sql::raw('COUNT(');
                break;
            case \HackCompat\Database\Aggregate::Sum:
                $sql = \Hacklar\Sql::raw('SUM(');
                break;
            case \HackCompat\Database\Aggregate::Avg:
                $sql = \Hacklar\Sql::raw('AVG(');
                break;
            case \HackCompat\Database\Aggregate::Min:
                $sql = \Hacklar\Sql::raw('MIN(');
                break;
            case \HackCompat\Database\Aggregate::Max:
                $sql = \Hacklar\Sql::raw('MAX(');
                break;
        }
        if (C\is_empty($columns)) {
            $sql = $sql->then(\Hacklar\Sql::raw('*'));
        } else {
            if ($this->distinct)
                $sql = $sql->then(\Hacklar\Sql::raw('DISTINCT '));
            $sql = $sql->then(\Hacklar\Sql::join(
                Vec\map(
                    $columns,
                    $column ==>
                        $this->columnSql($this->namedColumn($column)->name()),
                ),
                \Hacklar\Sql::raw(', '),
            ));
        }
        return $this->aggregateExpression($sql->then(\Hacklar\Sql::raw(')')));
    }

    // The aggregate as a number: 0 for no result, and text read as an
    // integer, or as a float when it has a decimal point.
    public async function numericAggregate(
        \HackCompat\Database\Aggregate $function,
        Label<TFields, \Hacklar\NamedColumn> ...$columns
    ): Awaitable<num> {
        $result = await $this->aggregate($function, ...$columns);
        if ($result is int || $result is float) return $result;
        if (
            $result is null ||
            $result === false ||
            $result === '' ||
            $result === '0'
        )
            return 0;
        $text = (string)\Hacklar\Value::scalar($result);
        return Str\contains($text, '.') ? (float)$text : (int)$text;
    }

    // Laravel's base grammar compiles this as FOR UPDATE; only PostgreSQL
    // has FOR NO KEY UPDATE.
    public function lockForNoKeyUpdate(): this {
        return $this->lockForUpdate();
    }

    // The connection's post-processor, or the dialect's when the builder
    // runs on a transaction or scope.
    public function getProcessor(
    ): \Illuminate\Database\Query\Processors\Processor {
        $db = $this->db;
        if ($db is \Illuminate\Database\Connection)
            return $db->getPostProcessor();
        if ($db is \Hacklar\ReadWriteConnection)
            return $db->writer()->getPostProcessor();
        return $db->dialect() === \Hacklar\Dialect::MYSQL
            ? new Processors\MySqlProcessor()
            : new Processors\SQLiteProcessor();
    }

    // The bindings of each clause, keyed as Laravel's $bindings property.
    public function getRawBindings(): dict<string, vec<\HackCompat\Scalar>> {
        $bindings = (vec<\Hacklar\Sql> $parts) ==>
            Vec\flatten(Vec\map($parts, $part ==> $part->bindings()));
        $having = $this->havingClause();
        $from = $this->fromExpression;
        return dict[
            'select' => $this->projection()->bindings(),
            'from' => $from is null ? vec[] : $from->bindings(),
            'join' => $bindings($this->joins),
            'where' => $this->predicate()->bindings(),
            'groupBy' => $bindings($this->groups),
            'having' => $having is null ? vec[] : $having->bindings(),
            'order' => $bindings($this->orderTerms()),
            'union' => $bindings(Vec\map($this->unions, $union ==> $union[1])),
            'unionOrder' => $bindings($this->unionOrders),
        ];
    }

    // The bindings without expressions, which carry their own.
    public function cleanBindings(
        vec<mixed> $bindings,
    ): vec<\HackCompat\Scalar> {
        $clean = vec[];
        foreach ($bindings as $binding) {
            if ($binding is \Illuminate\Contracts\Database\Query\Expression)
                continue;
            $clean[] = $this->castBinding($binding);
        }
        return $clean;
    }

    // A binding as the driver takes it; Hack enums are already scalars.
    public function castBinding(mixed $value): \HackCompat\Scalar {
        return \Hacklar\Value::scalar($value);
    }

    // Adds where clauses, such as another query's conditions, joined with
    // AND. Laravel takes its where arrays and their bindings separately;
    // each fragment here carries its bindings.
    public function mergeWheres(vec<\Hacklar\Sql> $wheres): this {
        foreach ($wheres as $where)
            $this->condition($where);
        return $this;
    }

    // Keeps the first $value rows of each $column group, in the query's
    // order, as Laravel does for eager-load limits.
    public function groupLimit<T>(
        int $value,
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        if ($value >= 0)
            $this->groupLimit = tuple($value, $this->name($column));
        return $this;
    }

    // Removes the row number that a group limit adds to each row.
    protected function withoutGroupLimitKeys(
        vec<\HackCompat\RawRow> $items,
    ): vec<\HackCompat\RawRow> {
        if ($this->groupLimit is null) return $items;
        return Vec\map($items, $item ==> {
            unset($item['laravel_row']);
            return $item;
        });
    }

    private function insertRow(
        this::TInsert $row,
    ): dict<string, \HackCompat\Scalar> {
        return \Hacklar\Writes::fields(Shapes::toDict($row), static::FIELDS);
    }

    // Inserts the rows; Laravel also takes a single row.
    public async function insert(vec<this::TInsert> $values): Awaitable<bool> {
        if (C\is_empty($values)) return true;
        $builder = $this->applyBeforeQueryCallbacks();
        await $builder->db->execute(
            $builder->getGrammar()->compileInsert(
                static::TABLE,
                Vec\map($values, $row ==> $builder->insertRow($row)),
            ),
        );
        return true;
    }

    // Inserts the row and returns its auto-increment id.
    public async function insertGetId(
        this::TInsert $values,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $sequence = null,
    ): Awaitable<int> {
        $builder = $this->applyBeforeQueryCallbacks();
        $sql = $builder->getGrammar()->compileInsertGetId(
            static::TABLE,
            $builder->insertRow($values),
            $sequence,
        );
        return await $builder->getProcessor()
            ->processInsertGetId($builder->db, $sql, $sequence);
    }

    // Inserts the rows, skipping ones that violate a unique key; returns
    // the number inserted.
    public async function insertOrIgnore(
        vec<this::TInsert> $values,
    ): Awaitable<int> {
        if (C\is_empty($values)) return 0;
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->db->execute(
            $builder->getGrammar()->compileInsertOrIgnore(
                static::TABLE,
                Vec\map($values, $row ==> $builder->insertRow($row)),
            ),
        );
        return $result['affected'];
    }

    // Inserts the rows, skipping conflicts on $uniqueBy (or any unique
    // key), and returns the inserted rows' $returning columns, or every
    // column when null. SQLite only, as in Laravel.
    public async function insertOrIgnoreReturning(
        vec<this::TInsert> $values,
        ?vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $returning = null,
        ?vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $uniqueBy = null,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        if (C\is_empty($values)) return vec[];
        if ($uniqueBy is nonnull && C\is_empty($uniqueBy))
            throw new \InvalidArgumentException(
                'The unique columns must not be empty.',
            );
        if ($returning is nonnull && C\is_empty($returning))
            throw new \InvalidArgumentException(
                'The returning columns must not be empty.',
            );
        $names = (vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns) ==>
            Vec\map($columns, $column ==> $column->name());
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->db->execute(
            $builder->getGrammar()->compileInsertOrIgnoreReturning(
                static::TABLE,
                Vec\map($values, $row ==> $builder->insertRow($row)),
                $returning is null ? static::FIELDS : $names($returning),
                $uniqueBy is null ? null : $names($uniqueBy),
            ),
        );
        return $result['rows'];
    }

    // Inserts the query's rows into the columns, or into every column when
    // none are given; returns the number inserted.
    public function insertUsing<TOther>(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        Builder<TOther> $query,
    ): Awaitable<int> {
        return $this->insertSelect($columns, $query, false);
    }

    public function insertOrIgnoreUsing<TOther>(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        Builder<TOther> $query,
    ): Awaitable<int> {
        return $this->insertSelect($columns, $query, true);
    }

    private async function insertSelect<TOther>(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        Builder<TOther> $query,
        bool $ignore,
    ): Awaitable<int> {
        $builder = $this->applyBeforeQueryCallbacks();
        $grammar = $builder->getGrammar();
        $names = Vec\map($columns, $column ==> $column->name());
        $select = $query->toSql();
        $result = await $builder->db->execute(
            $ignore
                ? $grammar->compileInsertOrIgnoreUsing(
                    static::TABLE,
                    $names,
                    $select,
                )
                : $grammar->compileInsertUsing(static::TABLE, $names, $select),
        );
        return $result['affected'];
    }

    // Updates the first row matching $attributes with $values, or inserts
    // both when none matches. Laravel adds the attributes as where clauses
    // to this query and also takes a callback for the values; this filters
    // a copy.
    public async function updateOrInsert(
        this::TInsert $attributes,
        ?this::TUpdate $values = null,
    ): Awaitable<bool> {
        $match = $this->insertRow($attributes);
        $changes = $values is null
            ? dict[]
            : \Hacklar\Writes::fields(Shapes::toDict($values), static::FIELDS);
        $query = clone $this;
        foreach ($match as $name => $value)
            $query->condition(
                $query->compareColumn($name, \Hacklar\Comparison::EQ, $value),
            );
        if (!(await (clone $query)->exists())) {
            $builder = $this->applyBeforeQueryCallbacks();
            await $builder->db->execute(
                $builder->getGrammar()->compileInsert(
                    static::TABLE,
                    vec[Dict\merge($match, $changes)],
                ),
            );
            return true;
        }
        if (C\is_empty($changes)) return true;
        return (await $query->limit(1)->updateRows($changes)) > 0;
    }

    // Updates the matching rows, without Eloquent's timestamps or scopes'
    // write rules; returns the number changed.
    private async function updateRows(
        dict<string, \HackCompat\Scalar> $values,
    ): Awaitable<int> {
        $builder = $this->applyBeforeQueryCallbacks();
        $result = await $builder->db->execute(
            $builder->getGrammar()->compileUpdate(shape(
                'table' => static::TABLE,
                'values' => $values,
                'joins' => $builder->joins,
                'orders' => $builder->orderTerms(),
                'where' => $builder->predicate(),
                'limit' => $builder->take,
                'rowids' => $builder->selectSql(
                    \Hacklar\Sql::column($builder->tableName(), 'rowid'),
                ),
            )),
        );
        return $result['affected'];
    }

    // Laravel's update(): the matching rows get the typed changes, without
    // Eloquent's timestamps or scope write rules. Generated queries override
    // it to add them.
    public function update(this::TUpdate $values): Awaitable<int> {
        return $this->updateRows(
            \Hacklar\Writes::fields(Shapes::toDict($values), static::FIELDS),
        );
    }

    public function increment<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
        ?this::TUpdate $extra = null,
    ): Awaitable<int> {
        return $this->stepEach(
            vec[tuple($this->column($column)->name(), $amount)],
            \Hacklar\Sql::raw(' + '),
            $this->extraFields($extra),
        );
    }

    public function decrement<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
        ?this::TUpdate $extra = null,
    ): Awaitable<int> {
        return $this->stepEach(
            vec[tuple($this->column($column)->name(), $amount)],
            \Hacklar\Sql::raw(' - '),
            $this->extraFields($extra),
        );
    }

    // Several numeric columns in one UPDATE, given as enum class members
    // with their amounts: vec[tuple(UsersFields::score, 2)].
    public function incrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        ?this::TUpdate $extra = null,
    ): Awaitable<int> {
        return $this->stepEach(
            Vec\map($columns, $c ==> tuple($c[0]->name(), $c[1])),
            \Hacklar\Sql::raw(' + '),
            $this->extraFields($extra),
        );
    }

    public function decrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        ?this::TUpdate $extra = null,
    ): Awaitable<int> {
        return $this->stepEach(
            Vec\map($columns, $c ==> tuple($c[0]->name(), $c[1])),
            \Hacklar\Sql::raw(' - '),
            $this->extraFields($extra),
        );
    }

    // Adds each amount to its column in the matching rows. The Eloquent
    // builder overrides this to check the columns are writable, apply its
    // scopes and touch the updated-at column.
    protected async function stepEach(
        vec<(string, num)> $steps,
        \Hacklar\Sql $operator,
        dict<string, \HackCompat\Scalar> $extra = dict[],
    ): Awaitable<int> {
        $builder = $this->applyBeforeQueryCallbacks();
        $sql = \Hacklar\Sql::raw('UPDATE ')
            ->then(\Hacklar\Sql::identifier(static::TABLE))
            ->then(\Hacklar\Sql::raw(' SET '))
            ->then(static::stepAssignments($steps, $operator));
        if (!C\is_empty($extra))
            $sql = $sql->then(\Hacklar\Sql::raw(', '))
                ->then(\Hacklar\Writes::assignments($extra));
        $where = $builder->getWhereCondition();
        if ($where is nonnull)
            $sql = $sql->then(\Hacklar\Sql::raw(' WHERE '))->then($where);
        $result = await $builder->db->execute($sql);
        return $result['affected'];
    }

    // The extra columns an increment or decrement also sets, as Laravel's
    // $extra array.
    private function extraFields(
        ?this::TUpdate $extra,
    ): dict<string, \HackCompat\Scalar> {
        return $extra is null
            ? dict[]
            : \Hacklar\Writes::fields(Shapes::toDict($extra), static::FIELDS);
    }

    // "column = column + amount" for each step.
    protected static function stepAssignments(
        vec<(string, num)> $steps,
        \Hacklar\Sql $operator,
    ): \Hacklar\Sql {
        invariant(!C\is_empty($steps), 'Nothing to increment');
        $assignments = vec[];
        foreach ($steps as list($name, $amount)) {
            $field = \Hacklar\Sql::identifier($name);
            $assignments[] = $field->then(\Hacklar\Sql::raw(' = '))
                ->then($field)
                ->then($operator)
                ->then(\Hacklar\Sql::value(\Hacklar\Value::scalar($amount)));
        }
        return \Hacklar\Sql::join($assignments, \Hacklar\Sql::raw(', '));
    }

    // The row count for a paginator: the query without its order, limit
    // and offset.
    public function getCountForPagination(): Awaitable<int> {
        return $this->cloneWithout(vec['orders', 'limit', 'offset'])->count();
    }

    // PostgreSQL's UPDATE ... FROM; MySQL and SQLite throw, as in Laravel.
    public function updateFrom(this::TUpdate $values): Awaitable<int> {
        throw new \LogicException(
            'This database engine does not support the updateFrom method.',
        );
    }

    // Removes every row of the table, ignoring where clauses.
    public async function truncate(): Awaitable<void> {
        await \HackCompat\Database\TableTruncator::truncate(
            $this->db,
            $this->getGrammar(),
            static::TABLE,
        );
    }
}
