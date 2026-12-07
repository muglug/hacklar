namespace Illuminate\Database\Query;

use namespace HH\Lib\{C, Str, Vec};
use type HH\EnumClass\Label;

// Builds queries against one table. Columns are enum class labels on the
// table's generated fields class, so the typechecker rejects unknown columns
// and mismatched values; raw fragments go through \Hacklar\Sql.
abstract class Builder<TFields> {
    use \Illuminate\Support\Traits\Conditionable;

    abstract const string TABLE;
    abstract const vec<string> FIELDS;
    abstract protected function column<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Column<T>;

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
    protected vec<\Hacklar\Sql> $groups = vec[];
    protected ?IndexHint $indexHint = null;
    protected ?int $timeout = null;
    // HAVING terms in order, each with whether it joins with OR, as Laravel
    // compiles them: no precedence grouping beyond havingNested.
    protected vec<(bool, \Hacklar\Sql)> $havings = vec[];
    private vec<(function(this): mixed)> $beforeQueryCallbacks = vec[];

    public function __construct(protected \Hacklar\Executor $db) {}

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
    }

    protected function fromWhere(): \Hacklar\Sql {
        return $this->fromPredicate($this->predicate());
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

    protected function document<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Sql {
        return \Hacklar\Sql::column(static::TABLE, $this->column($key)->name());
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

    public function whereJsonOverlaps<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $present = true,
    ): this {
        return $this->condition(\Hacklar\JsonQuery::overlaps(
            $this->db->dialect(),
            $this->document($key),
            $path,
            $values,
            $present,
        ));
    }

    public function orWhereJsonOverlaps<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return
            $this->orGroup($q ==> $q->whereJsonOverlaps($key, $path, $values));
    }

    public function whereJsonDoesntOverlap<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->whereJsonOverlaps($key, $path, $values, false);
    }

    public function orWhereJsonDoesntOverlap<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonDoesntOverlap($key, $path, $values),
        );
    }

    // MySQL MATCH ... AGAINST over FULLTEXT-indexed columns, given as enum
    // class members so columns of any text type can be listed together.
    public function whereFullText(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        string $value,
        bool $booleanMode = false,
    ): this {
        if ($this->db->dialect() !== \Hacklar\Dialect::MYSQL)
            throw new \RuntimeException(
                'This database engine does not support fulltext search operations.',
            );
        invariant(!C\is_empty($columns), 'Full text search needs columns');
        $names = Vec\map(
            $columns,
            $column ==> \Hacklar\Sql::column(static::TABLE, $column->name()),
        );
        return $this->condition(
            \Hacklar\Sql::raw('MATCH (')
                ->then(\Hacklar\Sql::join($names, \Hacklar\Sql::raw(', ')))
                ->then(\Hacklar\Sql::raw(') AGAINST ('))
                ->then(\Hacklar\Sql::value($value))
                ->then(
                    $booleanMode
                        ? \Hacklar\Sql::raw(' IN BOOLEAN MODE)')
                        : \Hacklar\Sql::raw(' IN NATURAL LANGUAGE MODE)'),
                ),
        );
    }

    public function orWhereFullText(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        string $value,
        bool $booleanMode = false,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereFullText($columns, $value, $booleanMode),
        );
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
        if ($this->db->dialect() !== \Hacklar\Dialect::MYSQL)
            throw new \RuntimeException(
                'This database engine does not support binary comparison operations.',
            );
        return \Hacklar\Sql::identifier($this->column($key)->name())
            ->then(
                $not
                    ? \Hacklar\Sql::raw(' != binary ')
                    : \Hacklar\Sql::raw(' = binary '),
            )
            ->then(\Hacklar\Sql::value($value));
    }

    // Compares a row of columns with a row of values, as "(a, b) > (?, ?)".
    public function whereRowValues(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        \Hacklar\Comparison $operator,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->condition(self::rowValues($columns, $operator, $values));
    }

    public function orWhereRowValues(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        \Hacklar\Comparison $operator,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return
            $this->alternative(self::rowValues($columns, $operator, $values));
    }

    private static function rowValues(
        vec<\HH\MemberOf<TFields, \Hacklar\NamedColumn>> $columns,
        \Hacklar\Comparison $operator,
        vec<\HackCompat\Scalar> $values,
    ): \Hacklar\Sql {
        if (C\count($columns) !== C\count($values))
            throw new \InvalidArgumentException(
                'The number of columns must match the number of values',
            );
        $names = Vec\map(
            $columns,
            $column ==> \Hacklar\Sql::identifier($column->name()),
        );
        return \Hacklar\Sql::join($names, \Hacklar\Sql::raw(', '))
            ->parens()
            ->then(self::operator($operator))
            ->then(
                \Hacklar\Sql::join(
                    Vec\map($values, $value ==> \Hacklar\Sql::value($value)),
                    \Hacklar\Sql::raw(', '),
                )->parens(),
            );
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
        return $this->condition(
            \Hacklar\Sql::inList($this->column($column)->name(), $values),
        );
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
        $empty = clone $this;
        $empty->setConditions(vec[]);
        return $group($empty)->conditions();
    }

    private function alternative(\Hacklar\Sql $clause): this {
        if (C\is_empty($this->clauses)) return $this->condition($clause);
        $this->disjuncts[] = \Hacklar\Sql::allOf($this->clauses)->parens();
        $this->clauses = vec[$clause];
        return $this;
    }

    // Adds the group's clauses as one alternative: "... or (group)".
    private function orGroup(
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

    public function limit(int $value, int $offset = 0): this {
        invariant($value >= 0 && $offset >= 0, 'Negative limit or offset');
        $next = $this;
        $next->take = $value;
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

    protected function select(\Hacklar\Sql $columns): \Hacklar\Sql {
        $sql = $this->selectKeyword()
            ->then(
                $this->distinct
                    ? \Hacklar\Sql::raw('DISTINCT ')
                    : \Hacklar\Sql::raw(''),
            )
            ->then($columns)
            ->then($this->fromWhere())
            ->then($this->groupingSql());
        if (!C\is_empty($this->orders) || !C\is_empty($this->rawOrders)) {
            $sql = $sql->then(\Hacklar\Sql::raw(' ORDER BY '))
                ->then($this->orderSql());
        }
        $offset = $this->skip ?? 0;
        if ($this->take is nonnull) {
            $sql = $sql->then(\Hacklar\Sql::raw(' LIMIT '))
                ->then(\Hacklar\Sql::value($this->take));
        } else if ($offset > 0) {
            // Both engines need a LIMIT before an OFFSET.
            $sql = $sql->then(
                $this->db->dialect() === \Hacklar\Dialect::MYSQL
                    ? \Hacklar\Sql::raw(' LIMIT 18446744073709551615')
                    : \Hacklar\Sql::raw(' LIMIT -1'),
            );
        }
        if ($offset > 0)
            $sql = $sql->then(\Hacklar\Sql::raw(' OFFSET '))
                ->then(\Hacklar\Sql::value($offset));
        if ($this->locking) {
            $sql = $sql->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        } else if ($this->sharedLocking) {
            $sql = $sql->then(\Hacklar\Sql::raw(' LOCK IN SHARE MODE'));
        }
        return $sql;
    }

    protected function orderSql(): \Hacklar\Sql {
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
        foreach ($this->rawOrders as $order)
            $orders[] = $order;
        return \Hacklar\Sql::join($orders, \Hacklar\Sql::raw(', '));
    }

    // SELECT, with MySQL's execution time hint when a timeout is set.
    protected function selectKeyword(): \Hacklar\Sql {
        $timeout = $this->timeout;
        if (
            $timeout is null || $this->db->dialect() !== \Hacklar\Dialect::MYSQL
        )
            return \Hacklar\Sql::raw('SELECT ');
        return \Hacklar\Sql::raw('SELECT /*+ MAX_EXECUTION_TIME(')
            ->then(\Hacklar\Sql::integer($timeout * 1000))
            ->then(\Hacklar\Sql::raw(') */ '));
    }

    protected function fromPredicate(\Hacklar\Sql $predicate): \Hacklar\Sql {
        return \Hacklar\Sql::raw(' FROM ')
            ->then(\Hacklar\Sql::identifier(static::TABLE))
            ->then($this->indexHintSql())
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then($predicate);
    }

    public async function count(): Awaitable<int> {
        $builder = $this->applyBeforeQueryCallbacks();
        $r = await $builder->read(
            \Hacklar\Sql::raw('SELECT COUNT(*) AS n')
                ->then($builder->fromWhere())
                ->then($builder->groupingSql()),
        );
        return \Hacklar\Value::integer($r['rows'][0]['n'] ?? null);
    }

    public async function countDistinct<T as \HackCompat\Scalar>(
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
        $builder = $this->applyBeforeQueryCallbacks();
        if ($builder->take === 0) return false;
        $result = await $builder->read(
            $builder->limit(1, $builder->skip ?? 0)
                ->select(\Hacklar\Sql::raw('1')),
        );
        return !C\is_empty($result['rows']);
    }

    public async function sum<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<num> {
        $value = await $this->aggregate(
            $this->aggregateField($column, \Hacklar\Sql::raw('SUM')),
        );
        return $value is null ? 0 : \Hacklar\Value::number($value);
    }

    public async function average<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): Awaitable<?float> {
        $value = await $this->aggregate(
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
        $value = await $this->aggregate($this->aggregateField($key, $function));
        if ($value is null) return null;
        $column = $this->column($key);
        return $column->read(dict[$column->name() => $value]);
    }

    protected function aggregateField<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Sql $function,
    ): \Hacklar\Sql {
        return $function->then(
            \Hacklar\Sql::identifier($this->column($key)->name())->parens(),
        );
    }

    protected async function aggregate(
        \Hacklar\Sql $expression,
    ): Awaitable<mixed> {
        $builder = $this->applyBeforeQueryCallbacks();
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
            $builder->select(\Hacklar\Sql::identifier($definition->name())),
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
        $fields = vec[];
        foreach (static::FIELDS as $name)
            $fields[] = \Hacklar\Sql::identifier($name);
        return $this->applyBeforeQueryCallbacks()
            ->select(\Hacklar\Sql::join($fields, \Hacklar\Sql::raw(', ')));
    }

    public function getBindings(): vec<\HackCompat\Scalar> {
        return $this->toSql()->bindings();
    }

    public function distinct(): this {
        $this->distinct = true;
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

    // MySQL takes USE, FORCE and IGNORE INDEX with a comma-separated list.
    // SQLite only has INDEXED BY for one forced index and ignores the rest,
    // as Laravel's SQLite grammar does.
    protected function indexHintSql(): \Hacklar\Sql {
        $hint = $this->indexHint;
        if ($hint is null) return \Hacklar\Sql::raw('');
        $indexes = Vec\map(Str\split($hint->index, ','), $i ==> Str\trim($i));
        if ($this->db->dialect() !== \Hacklar\Dialect::MYSQL) {
            if (
                $hint->type !== \HackCompat\Database\IndexHintType::FORCE ||
                C\count($indexes) > 1 ||
                Str\lowercase($indexes[0]) === 'primary'
            ) return \Hacklar\Sql::raw('');
            return \Hacklar\Sql::raw(' INDEXED BY ')
                ->then(\Hacklar\Sql::identifier($indexes[0]));
        }
        $list = \Hacklar\Sql::join(
            Vec\map($indexes, $i ==> \Hacklar\Sql::identifier($i)),
            \Hacklar\Sql::raw(', '),
        )->parens();
        switch ($hint->type) {
            case \HackCompat\Database\IndexHintType::USE:
                return \Hacklar\Sql::raw(' USE INDEX ')->then($list);
            case \HackCompat\Database\IndexHintType::FORCE:
                return \Hacklar\Sql::raw(' FORCE INDEX ')->then($list);
            case \HackCompat\Database\IndexHintType::IGNORE:
                return \Hacklar\Sql::raw(' IGNORE INDEX ')->then($list);
        }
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
        $field = $this->field($column);
        $sql = \Hacklar\Sql::raw('CASE');
        foreach ($values as $position => $value)
            $sql = $sql->then(\Hacklar\Sql::raw(' WHEN '))
                ->then($field)
                ->then(\Hacklar\Sql::raw(' = '))
                ->then(\Hacklar\Sql::value($value))
                ->then(\Hacklar\Sql::raw(' THEN '))
                ->then(\Hacklar\Sql::integer($position));
        return $this->orderByRaw($sql->then(\Hacklar\Sql::raw(' END')));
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

    public function groupBy<T>(Label<TFields, \Hacklar\Column<T>> $key): this {
        $this->groups[] = $this->field($key);
        return $this;
    }

    public function groupByRaw(\Hacklar\Sql $sql): this {
        $this->groups[] = $sql;
        return $this;
    }

    public function having<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->addHaving(
            false,
            $this->havingComparison($key, $value, $operator),
        );
    }

    public function orHaving<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->addHaving(
            true,
            $this->havingComparison($key, $value, $operator),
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
            $this->field($columns)->then(\Hacklar\Sql::raw(' IS NULL')),
        );
    }

    public function orHavingNull<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->addHaving(
            true,
            $this->field($column)->then(\Hacklar\Sql::raw(' IS NULL')),
        );
    }

    public function havingNotNull<T>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->addHaving(
            false,
            $this->field($columns)->then(\Hacklar\Sql::raw(' IS NOT NULL')),
        );
    }

    public function orHavingNotNull<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->addHaving(
            true,
            $this->field($column)->then(\Hacklar\Sql::raw(' IS NOT NULL')),
        );
    }

    public function havingBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        return $this->addHaving(
            false,
            $this->havingRange($key, $low, $high, false),
        );
    }

    public function orHavingBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        return $this->addHaving(
            true,
            $this->havingRange($key, $low, $high, false),
        );
    }

    public function havingNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        return $this->addHaving(
            false,
            $this->havingRange($key, $low, $high, true),
        );
    }

    public function orHavingNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        return
            $this->addHaving(true, $this->havingRange($key, $low, $high, true));
    }

    // Parenthesizes the HAVING terms the callback adds.
    public function havingNested(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
        bool $or = false,
    ): this {
        $scratch = clone $this;
        $scratch->havings = vec[];
        $nested = $group($scratch)->havingClause();
        if ($nested is null) return $this;
        return $this->addHaving($or, $nested->parens());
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
        return \Hacklar\Sql::compare($this->name($key), $operator, $value);
    }

    private function havingRange<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
        bool $not,
    ): \Hacklar\Sql {
        invariant(
            $low is nonnull && $high is nonnull,
            'BETWEEN needs two bounds',
        );
        return $this->field($key)
            ->then(
                $not
                    ? \Hacklar\Sql::raw(' NOT BETWEEN ')
                    : \Hacklar\Sql::raw(' BETWEEN '),
            )
            ->then(\Hacklar\Sql::value(\Hacklar\Value::scalar($low)))
            ->then(\Hacklar\Sql::raw(' AND '))
            ->then(\Hacklar\Sql::value(\Hacklar\Value::scalar($high)));
    }

    private function havingClause(): ?\Hacklar\Sql {
        $sql = null;
        foreach ($this->havings as list($or, $clause)) {
            $sql = $sql is null
                ? $clause
                : $sql->then(
                    $or
                        ? \Hacklar\Sql::raw(' OR ')
                        : \Hacklar\Sql::raw(' AND '),
                )
                    ->then($clause);
        }
        return $sql;
    }

    // The GROUP BY and HAVING clauses, or nothing.
    protected function groupingSql(): \Hacklar\Sql {
        $sql = \Hacklar\Sql::raw('');
        if (!C\is_empty($this->groups))
            $sql = $sql->then(\Hacklar\Sql::raw(' GROUP BY '))
                ->then(
                    \Hacklar\Sql::join($this->groups, \Hacklar\Sql::raw(', ')),
                );
        $having = $this->havingClause();
        if ($having is nonnull)
            $sql = $sql->then(\Hacklar\Sql::raw(' HAVING '))->then($having);
        return $sql;
    }

    private function name<T>(Label<TFields, \Hacklar\Column<T>> $key): string {
        return $this->column($key)->name();
    }

    private function field<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Sql {
        return \Hacklar\Sql::identifier($this->name($key));
    }

    private static function operator(
        \Hacklar\Comparison $operator,
    ): \Hacklar\Sql {
        switch ($operator) {
            case \Hacklar\Comparison::EQ:
                return \Hacklar\Sql::raw(' = ');
            case \Hacklar\Comparison::NE:
                return \Hacklar\Sql::raw(' <> ');
            case \Hacklar\Comparison::GT:
                return \Hacklar\Sql::raw(' > ');
            case \Hacklar\Comparison::LT:
                return \Hacklar\Sql::raw(' < ');
            case \Hacklar\Comparison::GTE:
                return \Hacklar\Sql::raw(' >= ');
            case \Hacklar\Comparison::LTE:
                return \Hacklar\Sql::raw(' <= ');
        }
    }

    public function orWhere<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->where($key, $value, $operator));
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
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
    ): this {
        return $this->negate($group);
    }

    public function orWhereNot(
        (function(this): \Illuminate\Database\Query\Builder<TFields>) $group,
    ): this {
        return $this->orGroup($q ==> $q->negate($group));
    }

    public function whereNull<T>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->condition(
            $this->field($columns)->then(\Hacklar\Sql::raw(' IS NULL')),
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
            $this->field($columns)->then(\Hacklar\Sql::raw(' IS NOT NULL')),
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
            C\is_empty($values)
                ? \Hacklar\Sql::raw('1 = 1')
                : \Hacklar\Sql::raw('NOT ')->then(
                    \Hacklar\Sql::inList($this->name($column), $values)
                        ->parens(),
                ),
        );
    }

    public function orWhereNotIn<T as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->orGroup($q ==> $q->whereNotIn($column, $values));
    }

    public function orWhereBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        return $this->orGroup($q ==> $q->whereBetween($key, $low, $high));
    }

    public function whereNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        invariant(
            $low is nonnull && $high is nonnull,
            'BETWEEN needs two bounds',
        );
        return $this->condition(
            $this->field($key)
                ->then(\Hacklar\Sql::raw(' NOT BETWEEN '))
                ->then(\Hacklar\Sql::value(\Hacklar\Value::scalar($low)))
                ->then(\Hacklar\Sql::raw(' AND '))
                ->then(\Hacklar\Sql::value(\Hacklar\Value::scalar($high))),
        );
    }

    public function orWhereNotBetween<T as ?num>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $low,
        T $high,
    ): this {
        return $this->orGroup($q ==> $q->whereNotBetween($key, $low, $high));
    }

    private function betweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
        bool $not,
    ): \Hacklar\Sql {
        return $this->field($key)
            ->then(
                $not
                    ? \Hacklar\Sql::raw(' NOT BETWEEN ')
                    : \Hacklar\Sql::raw(' BETWEEN '),
            )
            ->then($this->field($low))
            ->then(\Hacklar\Sql::raw(' AND '))
            ->then($this->field($high));
    }

    public function whereBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return
            $this->condition($this->betweenColumns($key, $low, $high, false));
    }

    public function orWhereBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return
            $this->orGroup($q ==> $q->whereBetweenColumns($key, $low, $high));
    }

    public function whereNotBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return $this->condition($this->betweenColumns($key, $low, $high, true));
    }

    public function orWhereNotBetweenColumns<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereNotBetweenColumns($key, $low, $high),
        );
    }

    private function valueBetween<T as \HackCompat\Scalar>(
        T $value,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
        bool $not,
    ): \Hacklar\Sql {
        return \Hacklar\Sql::value($value)->then(
            $not
                ? \Hacklar\Sql::raw(' NOT BETWEEN ')
                : \Hacklar\Sql::raw(' BETWEEN '),
        )
            ->then($this->field($low))
            ->then(\Hacklar\Sql::raw(' AND '))
            ->then($this->field($high));
    }

    public function whereValueBetween<T as \HackCompat\Scalar>(
        T $value,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return
            $this->condition($this->valueBetween($value, $low, $high, false));
    }

    public function orWhereValueBetween<T as \HackCompat\Scalar>(
        T $value,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return
            $this->orGroup($q ==> $q->whereValueBetween($value, $low, $high));
    }

    public function whereValueNotBetween<T as \HackCompat\Scalar>(
        T $value,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return $this->condition($this->valueBetween($value, $low, $high, true));
    }

    public function orWhereValueNotBetween<T as \HackCompat\Scalar>(
        T $value,
        Label<TFields, \Hacklar\Column<T>> $low,
        Label<TFields, \Hacklar\Column<T>> $high,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereValueNotBetween($value, $low, $high),
        );
    }

    public function orWhereLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $pattern,
    ): this {
        return $this->orGroup($q ==> $q->whereLike($key, $pattern));
    }

    public function whereNotLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $pattern,
    ): this {
        return $this->condition(
            $this->field($key)
                ->then(\Hacklar\Sql::raw(' NOT LIKE '))
                ->then(\Hacklar\Sql::value($pattern)),
        );
    }

    public function orWhereNotLike<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $pattern,
    ): this {
        return $this->orGroup($q ==> $q->whereNotLike($key, $pattern));
    }

    public function whereColumn<T>(
        Label<TFields, \Hacklar\Column<T>> $first,
        Label<TFields, \Hacklar\Column<T>> $second,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            $this->field($first)
                ->then(self::operator($operator))
                ->then($this->field($second)),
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
            $this->field($column)
                ->then(
                    $this->db->dialect() === \Hacklar\Dialect::MYSQL
                        ? \Hacklar\Sql::raw(' <=> ')
                        : \Hacklar\Sql::raw(' IS '),
                )
                ->then(\Hacklar\Sql::value($value)),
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
                \Hacklar\Sql::compare($this->name($key), $operator, $value);
        return $clauses;
    }

    // Any of the columns matches the value.
    public function whereAny<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $keys,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            \Hacklar\Sql::anyOf($this->comparisons($keys, $value, $operator)),
        );
    }

    public function orWhereAny<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $keys,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereAny($keys, $value, $operator));
    }

    // Every column matches the value.
    public function whereAll<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $keys,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            \Hacklar\Sql::allOf($this->comparisons($keys, $value, $operator))
                ->parens(),
        );
    }

    public function orWhereAll<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $keys,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereAll($keys, $value, $operator));
    }

    // None of the columns matches the value.
    public function whereNone<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $keys,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            \Hacklar\Sql::raw('NOT ')->then(
                \Hacklar\Sql::anyOf(
                    $this->comparisons($keys, $value, $operator),
                ),
            ),
        );
    }

    public function orWhereNone<T as \HackCompat\Scalar>(
        vec<Label<TFields, \Hacklar\Column<T>>> $keys,
        T $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereNone($keys, $value, $operator));
    }

    public function whereExists<TOther>(Builder<TOther> $callback): this {
        return $this->condition(
            \Hacklar\Sql::raw('EXISTS ')->then($callback->toSql()->parens()),
        );
    }

    public function orWhereExists<TOther>(Builder<TOther> $callback): this {
        return $this->orGroup($q ==> $q->whereExists($callback));
    }

    public function whereNotExists<TOther>(Builder<TOther> $callback): this {
        return $this->condition(
            \Hacklar\Sql::raw('NOT EXISTS ')->then(
                $callback->toSql()->parens(),
            ),
        );
    }

    public function orWhereNotExists<TOther>(Builder<TOther> $callback): this {
        return $this->orGroup($q ==> $q->whereNotExists($callback));
    }

    // One part of a stored date or time, formatted the way both engines
    // compare it as text.
    private function datePart<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \HackCompat\Database\DatePart $part,
    ): \Hacklar\Sql {
        $field = $this->field($key)->parens();
        if ($this->db->dialect() === \Hacklar\Dialect::MYSQL) {
            switch ($part) {
                case \HackCompat\Database\DatePart::Date:
                    return \Hacklar\Sql::raw('DATE')->then($field);
                case \HackCompat\Database\DatePart::Time:
                    // TIME() of a text column keeps microseconds, which a
                    // plain HH:MM:SS value would not match.
                    return \Hacklar\Sql::raw('TIME_FORMAT(')
                        ->then($this->field($key))
                        ->then(\Hacklar\Sql::raw(','))
                        ->then(\Hacklar\Sql::value('%H:%i:%s'))
                        ->then(\Hacklar\Sql::raw(')'));
                case \HackCompat\Database\DatePart::Day:
                    return \Hacklar\Sql::raw('DAY')->then($field);
                case \HackCompat\Database\DatePart::Month:
                    return \Hacklar\Sql::raw('MONTH')->then($field);
                case \HackCompat\Database\DatePart::Year:
                    return \Hacklar\Sql::raw('YEAR')->then($field);
            }
        }
        switch ($part) {
            case \HackCompat\Database\DatePart::Date:
                $format = \Hacklar\Sql::raw("strftime('%%Y-%%m-%%d', ");
                break;
            case \HackCompat\Database\DatePart::Time:
                $format = \Hacklar\Sql::raw("strftime('%%H:%%M:%%S', ");
                break;
            case \HackCompat\Database\DatePart::Day:
                $format = \Hacklar\Sql::raw("strftime('%%d', ");
                break;
            case \HackCompat\Database\DatePart::Month:
                $format = \Hacklar\Sql::raw("strftime('%%m', ");
                break;
            case \HackCompat\Database\DatePart::Year:
                $format = \Hacklar\Sql::raw("strftime('%%Y', ");
                break;
        }
        return $format->then($this->field($key))
            ->then(\Hacklar\Sql::raw(')'));
    }

    private function compareDatePart<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \HackCompat\Database\DatePart $part,
        string $value,
        \Hacklar\Comparison $operator,
    ): this {
        return $this->condition(
            $this->datePart($key, $part)
                ->then(self::operator($operator))
                ->then(\Hacklar\Sql::value($value)),
        );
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
        Label<TFields, \Hacklar\Column<T>> $key,
        string $date,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $key,
            \HackCompat\Database\DatePart::Date,
            $date,
            $operator,
        );
    }

    public function orWhereDate<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $date,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereDate($key, $date, $operator));
    }

    public function whereTime<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $time,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $key,
            \HackCompat\Database\DatePart::Time,
            $time,
            $operator,
        );
    }

    public function orWhereTime<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        string $time,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereTime($key, $time, $operator));
    }

    public function whereDay<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        int $day,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $key,
            \HackCompat\Database\DatePart::Day,
            self::datePartValue(
                \HackCompat\Database\DatePart::Day,
                (string)$day,
            ),
            $operator,
        );
    }

    public function orWhereDay<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        int $day,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereDay($key, $day, $operator));
    }

    public function whereMonth<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        int $month,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $key,
            \HackCompat\Database\DatePart::Month,
            self::datePartValue(
                \HackCompat\Database\DatePart::Month,
                (string)$month,
            ),
            $operator,
        );
    }

    public function orWhereMonth<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        int $month,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereMonth($key, $month, $operator));
    }

    public function whereYear<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        int $year,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->compareDatePart(
            $key,
            \HackCompat\Database\DatePart::Year,
            (string)$year,
            $operator,
        );
    }

    public function orWhereYear<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        int $year,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->orGroup($q ==> $q->whereYear($key, $year, $operator));
    }

    private static function currentTime(): \DateTimeImmutable {
        return new \DateTimeImmutable();
    }

    private function relativeToNow<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Comparison $operator,
    ): this {
        return $this->condition(\Hacklar\Sql::compare(
            $this->name($key),
            $operator,
            self::currentTime()->format('Y-m-d H:i:s') as string,
        ));
    }

    private function relativeToToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        \Hacklar\Comparison $operator,
    ): this {
        return $this->whereDate(
            $key,
            self::currentTime()->format('Y-m-d') as string,
            $operator,
        );
    }

    public function wherePast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToNow($columns, \Hacklar\Comparison::LT);
    }

    public function orWherePast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->wherePast($columns));
    }

    public function whereNowOrPast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToNow($columns, \Hacklar\Comparison::LTE);
    }

    public function orWhereNowOrPast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereNowOrPast($columns));
    }

    public function whereFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToNow($columns, \Hacklar\Comparison::GT);
    }

    public function orWhereFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereFuture($columns));
    }

    public function whereNowOrFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToNow($columns, \Hacklar\Comparison::GTE);
    }

    public function orWhereNowOrFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereNowOrFuture($columns));
    }

    public function whereToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToToday($columns, \Hacklar\Comparison::EQ);
    }

    public function orWhereToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereToday($columns));
    }

    public function whereBeforeToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToToday($columns, \Hacklar\Comparison::LT);
    }

    public function orWhereBeforeToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereBeforeToday($columns));
    }

    public function whereAfterToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToToday($columns, \Hacklar\Comparison::GT);
    }

    public function orWhereAfterToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereAfterToday($columns));
    }

    public function whereTodayOrBefore<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToToday($columns, \Hacklar\Comparison::LTE);
    }

    public function orWhereTodayOrBefore<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereTodayOrBefore($columns));
    }

    public function whereTodayOrAfter<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->relativeToToday($columns, \Hacklar\Comparison::GTE);
    }

    public function orWhereTodayOrAfter<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereTodayOrAfter($columns));
    }

    public function orderByDesc<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->orderBy($column, \Hacklar\Direction::DESC);
    }

    public function orderByRaw(\Hacklar\Sql $sql): this {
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
        if ($this->db->dialect() !== \Hacklar\Dialect::MYSQL) {
            invariant($seed is null, 'SQLite cannot seed a random order');
            return $this->orderByRaw(\Hacklar\Sql::raw('RANDOM()'));
        }
        return $this->orderByRaw(
            $seed is null
                ? \Hacklar\Sql::raw('RAND()')
                : \Hacklar\Sql::raw('RAND(')->then(\Hacklar\Sql::value($seed))
                    ->then(\Hacklar\Sql::raw(')')),
        );
    }

    // Drops every order, then orders by the column when one is given.
    public function reorder<T>(
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        \Hacklar\Direction $direction = \Hacklar\Direction::ASC,
    ): this {
        $this->orders = dict[];
        $this->orderExpressions = dict[];
        $this->rawOrders = vec[];
        return $column is null ? $this : $this->orderBy($column, $direction);
    }

    public function reorderDesc<T>(
        Label<TFields, \Hacklar\Column<T>> $column,
    ): this {
        return $this->reorder($column, \Hacklar\Direction::DESC);
    }

    public function take(int $value): this {
        invariant($value >= 0, 'Negative limit');
        $this->take = $value;
        return $this;
    }

    public function skip(int $value): this {
        invariant($value >= 0, 'Negative offset');
        $this->skip = $value;
        return $this;
    }

    public function offset(int $value): this {
        return $this->skip($value);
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
        $this->sharedLocking = $this->db->dialect() === \Hacklar\Dialect::MYSQL;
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
                ->select(\Hacklar\Sql::identifier($definition->name())),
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
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return
            $this->orGroup($q ==> $q->whereJsonContains($key, $path, $values));
    }

    public function whereJsonDoesntContain<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->whereJsonContains($key, $path, $values, false);
    }

    public function orWhereJsonDoesntContain<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonDoesntContain($key, $path, $values),
        );
    }

    public function whereJsonContainsKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
    ): this {
        return $this->whereJsonHasKey($key, $path);
    }

    public function orWhereJsonContainsKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<arraykey> $path,
    ): this {
        return $this->orGroup($q ==> $q->whereJsonContainsKey($column, $path));
    }

    public function whereJsonDoesntContainKey<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
    ): this {
        return $this->whereJsonHasKey($key, $path, false);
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
        Label<TFields, \Hacklar\Column<T>> $key,
        vec<arraykey> $path,
        \Hacklar\Comparison $comparison,
        int $length,
    ): this {
        return $this->orGroup(
            $q ==> $q->whereJsonLength($key, $path, $comparison, $length),
        );
    }

    // Laravel inlines integer lists; bound placeholders are equally safe.
    public function whereIntegerInRaw<T as ?int>(
        Label<TFields, \Hacklar\Column<T>> $column,
        vec<int> $values,
    ): this {
        return $this->condition(
            \Hacklar\Sql::inList($this->name($column), $values),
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
            C\is_empty($values)
                ? \Hacklar\Sql::raw('1 = 1')
                : \Hacklar\Sql::raw('NOT ')->then(
                    \Hacklar\Sql::inList($this->name($column), $values)
                        ->parens(),
                ),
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
                ->select(\Hacklar\Sql::identifier($definition->name())),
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
                ->select($expression->then(\Hacklar\Sql::raw(' AS lara_raw'))),
        );
        $row = C\first($result['rows']);
        return $row is null ? null : ($row['lara_raw'] ?? null);
    }

    // The engine's plan for this query.
    public async function explain(): Awaitable<vec<\HackCompat\RawRow>> {
        $result = await $this->read(
            (
                $this->db->dialect() === \Hacklar\Dialect::MYSQL
                    ? \Hacklar\Sql::raw('EXPLAIN ')
                    : \Hacklar\Sql::raw('EXPLAIN QUERY PLAN ')
            )->then($this->toSql()),
        );
        return $result['rows'];
    }

    // The query text with its bindings inlined, for logging and debugging.
    // Never execute it: run the query itself so values stay bound.
    // Writes the SQL and its bindings to standard output, for debugging.
    public function dump(): this {
        $sql = $this->toSql();
        \var_dump($sql->text(), $sql->bindings());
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
        $text = $sql->text();
        $bindings = $sql->bindings();
        $mysql = $this->db->dialect() === \Hacklar\Dialect::MYSQL;
        $out = '';
        $next = 0;
        $quote = null;
        $length = Str\length($text);
        for ($i = 0; $i < $length; $i++) {
            $char = $text[$i];
            if ($quote is nonnull) {
                if ($char === $quote) $quote = null;
                $out .= $char;
            } else if ($char === "'" || $char === '`' || $char === '"') {
                $quote = $char;
                $out .= $char;
            } else if ($char === '?' && $next < C\count($bindings)) {
                $out .= self::literal($bindings[$next], $mysql);
                $next++;
            } else {
                $out .= $char;
            }
        }
        return $out;
    }

    private static function literal(
        \HackCompat\Scalar $value,
        bool $mysql,
    ): string {
        if ($value is null) return 'NULL';
        if ($value is int) return (string)$value;
        if ($value is float) return (string)$value;
        $escaped = Str\replace($value, "'", "''");
        if ($mysql) $escaped = Str\replace($escaped, '\\', '\\\\');
        return "'".$escaped."'";
    }

    // Removes every row of the table, ignoring where clauses.
    public async function truncate(): Awaitable<void> {
        await $this->db->execute(
            (
                $this->db->dialect() === \Hacklar\Dialect::MYSQL
                    ? \Hacklar\Sql::raw('TRUNCATE TABLE ')
                    : \Hacklar\Sql::raw('DELETE FROM ')
            )->then(\Hacklar\Sql::identifier(static::TABLE)),
        );
    }
}
