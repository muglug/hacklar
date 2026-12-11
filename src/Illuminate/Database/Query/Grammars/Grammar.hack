namespace Illuminate\Database\Query\Grammars;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\{DatePart, IndexHintType};
use type Illuminate\Database\Query\{IndexHint, JoinClause, JoinLateralClause};
use type Hacklar\Sql;

// The parts of an update, as compileUpdate() takes them.
type UpdateComponents = shape(
    'table' => string,
    // The new value of each column; "column->path" keys set a JSON path.
    'values' => dict<string, \HackCompat\Scalar>,
    'joins' => vec<Sql>,
    'where' => Sql,
    ?'orders' => vec<Sql>,
    ?'limit' => ?int,
    // The query's select of its target rows' rowid, for engines that update
    // joined or limited rows by rowid.
    'rowids' => Sql,
);

// The parts of a delete, as compileDelete() takes them.
type DeleteComponents = shape(
    'table' => string,
    ?'alias' => ?string,
    'joins' => vec<Sql>,
    'where' => Sql,
    ?'orders' => vec<Sql>,
    ?'limit' => ?int,
    // The query's select of its target rows' rowid, for engines that delete
    // joined or limited rows by rowid.
    ?'rowids' => Sql,
);

// The parts of a select that the typed builder has collected, each
// already a checked fragment, as compileSelect() takes them.
type SelectComponents = shape(
    'columns' => Sql,
    'distinct' => bool,
    // FROM, index hint, joins and WHERE, as compileFrom(),
    // compileIndexHint(), compileJoins() and compileWheres() build them.
    'from' => Sql,
    ?'groups' => vec<Sql>,
    ?'havings' => ?Sql,
    ?'orders' => vec<Sql>,
    ?'limit' => ?int,
    ?'offset' => int,
    // true for FOR UPDATE, false for a shared lock, null for none.
    ?'lock' => ?bool,
    ?'timeout' => ?int,
);

/**
 * Laravel's query grammar. Laravel compiles a select from the builder's
 * loosely typed parts (wheres, joins, orders as arrays); the typed builder
 * builds each where clause as a checked \Hacklar\Sql fragment from column
 * labels as it is added, so compileSelect() takes those fragments in a
 * SelectComponents shape and the grammar owns the clause order and every
 * driver-specific piece: the timeout hint, limits without a LIMIT, locks,
 * index hints, random order, date parts, full-text and binary matches,
 * null-safe equality, JSON paths, savepoints and raw-SQL substitution.
 *
 * Laravel's where<Type>(), compileHaving*() and compileUpdate*() compilers
 * take the builder and one loosely typed where array. Here each takes the
 * clause's parts already compiled as fragments (a qualified column, a bound
 * value, a subquery) and the builder calls it as it adds the clause, so
 * they are public. Laravel's Macroable __call and __callStatic are not
 * ported: grammars are extended by subclassing.
 */
abstract class Grammar extends \Illuminate\Database\Grammar {
    use \Illuminate\Database\Concerns\CompilesJsonPaths;

    // The grammar's operators beyond the builder's, as Laravel's $operators.
    protected vec<string> $operators = vec[];
    // The bitwise operators, as Laravel's $bitwiseOperators.
    protected vec<string> $bitwiseOperators = vec[];

    public function __construct(
        protected ?\Illuminate\Database\Connection $connection = null,
    ) {}

    // The query grammar for a dialect.
    public static function for(\Hacklar\Dialect $dialect): Grammar {
        return $dialect === \Hacklar\Dialect::MYSQL
            ? new MySqlGrammar()
            : new SQLiteGrammar();
    }

    abstract public function dialect(): \Hacklar\Dialect;

    public function compileSelect(SelectComponents $query): Sql {
        return Sql::join(
            Vec\filter(
                $this->compileComponents($query),
                $component ==> $component->text() !== '',
            ),
            Sql::raw(''),
        );
    }

    // Each clause of the select in order, keyed as Laravel's components;
    // each after the columns starts with the space that separates it.
    protected function compileComponents(
        SelectComponents $query,
    ): dict<string, Sql> {
        $limit = $query['limit'] ?? null;
        $offset = $query['offset'] ?? 0;
        return dict[
            'columns' => $this->compileColumns(
                $query['columns'],
                $query['distinct'],
                $query['timeout'] ?? null,
            ),
            'from' => $query['from'],
            'groups' => $this->compileGroups($query['groups'] ?? vec[]),
            'havings' => $this->compileHavings($query['havings'] ?? null),
            'orders' => $this->compileOrders($query['orders'] ?? vec[]),
            'limit' => $limit is nonnull
                ? $this->compileLimit($limit)
                : ($offset > 0 ? $this->compileNoLimit() : Sql::raw('')),
            'offset' =>
                $offset > 0 ? $this->compileOffset($offset) : Sql::raw(''),
            'lock' => $this->compileLock($query['lock'] ?? null),
        ];
    }

    // "SELECT function([DISTINCT] columns) AS aggregate"; no columns
    // aggregates every row. The builder's aggregates select the expression
    // AS stat_value with any grouping, so it does not call this.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileAggregate(
        string $function,
        vec<Sql> $columns,
        bool $distinct = false,
    ): Sql {
        $column = C\is_empty($columns)
            ? Sql::raw('*')
            : ($distinct ? Sql::raw('DISTINCT ') : Sql::raw(''))
                ->then(Sql::join($columns, Sql::raw(', ')));
        return Sql::raw('SELECT ')
            ->then(self::aggregateFunction($function))
            ->then($column->parens())
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier('aggregate'));
    }

    private static function aggregateFunction(string $function): Sql {
        switch (Str\lowercase($function)) {
            case 'count':
                return Sql::raw('COUNT');
            case 'sum':
                return Sql::raw('SUM');
            case 'avg':
                return Sql::raw('AVG');
            case 'min':
                return Sql::raw('MIN');
            case 'max':
                return Sql::raw('MAX');
            default:
                throw new \InvalidArgumentException(
                    'Unsupported aggregate function ['.$function.'].',
                );
        }
    }

    // SELECT, any timeout hint, DISTINCT and the column list.
    public function compileColumns(
        Sql $columns,
        bool $distinct,
        ?int $timeout = null,
    ): Sql {
        return $this->compileSelectKeyword($timeout)
            ->then($distinct ? Sql::raw('DISTINCT ') : Sql::raw(''))
            ->then($columns);
    }

    protected function compileSelectKeyword(?int $_timeout): Sql {
        return Sql::raw('SELECT ');
    }

    public function compileFrom(string $table): Sql {
        return Sql::raw(' FROM ')->then(Sql::identifier($table));
    }

    // The engine's index hint, or nothing.
    public function compileIndexHint(?IndexHint $_indexHint): Sql {
        return Sql::raw('');
    }

    // A FROM clause over a subquery or raw expression, as fromSub() and
    // fromRaw() give it.
    public function compileFromExpression(Sql $expression): Sql {
        return Sql::raw(' FROM ')->then($expression);
    }

    // A table reference with an optional alias: "table AS alias".
    public function compileTableAlias(string $table, ?string $alias): Sql {
        $sql = Sql::identifier($table);
        return $alias is null
            ? $sql
            : $sql->then(Sql::raw(' AS '))->then(Sql::identifier($alias));
    }

    // A parenthesized subquery with its alias, as joinSub(), fromSub() and
    // selectSub() wrap one.
    public function compileSubquery(Sql $query, string $as): Sql {
        return $query->parens()
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier($as));
    }

    // The compiled joins, each preceded by a space.
    public function compileJoins(vec<Sql> $joins): Sql {
        return Sql::join(
            Vec\map($joins, $join ==> Sql::raw(' ')->then($join)),
            Sql::raw(''),
        );
    }

    // One join: "<TYPE> JOIN table [ON conditions]".
    public function compileJoin<TParent, TJoined>(
        JoinClause<TParent, TJoined> $join,
    ): Sql {
        if ($join is JoinLateralClause<_, _>)
            return $this->compileJoinLateral($join, $join->table);
        switch ($join->type) {
            case 'inner':
                $keyword = Sql::raw('INNER JOIN ');
                break;
            case 'left':
                $keyword = Sql::raw('LEFT JOIN ');
                break;
            case 'right':
                $keyword = Sql::raw('RIGHT JOIN ');
                break;
            case 'cross':
                $keyword = Sql::raw('CROSS JOIN ');
                break;
            case 'straight_join':
                if (!$this->supportsStraightJoins())
                    throw new \RuntimeException(
                        'This database engine does not support straight joins.',
                    );
                $keyword = Sql::raw('STRAIGHT_JOIN ');
                break;
            default:
                throw new \InvalidArgumentException(
                    'Unsupported join type ['.$join->type.'].',
                );
        }
        $sql = $keyword->then($join->table);
        $conditions = $join->getConditions();
        return $conditions is null
            ? $sql
            : $sql->then(Sql::raw(' '))
                ->then($this->concatenateWhereClauses(true, vec[$conditions]));
    }

    public function compileJoinLateral<TParent, TJoined>(
        JoinLateralClause<TParent, TJoined> $join,
        Sql $expression,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support lateral joins.',
        );
    }

    protected function supportsStraightJoins(): bool {
        return false;
    }

    // The base select followed by each UNION or UNION ALL query, then the
    // orders, limit and offset that apply to the whole union.
    public function compileUnions(
        Sql $select,
        vec<(bool, Sql)> $unions,
        vec<Sql> $orders = vec[],
        ?int $limit = null,
        ?int $offset = null,
    ): Sql {
        $sql = $this->wrapUnion($select);
        foreach ($unions as list($all, $query))
            $sql = $sql->then($this->compileUnion($query, $all));
        $sql = $sql->then($this->compileOrders($orders));
        if ($limit is nonnull) {
            $sql = $sql->then($this->compileLimit($limit));
        } else if (($offset ?? 0) > 0) {
            $sql = $sql->then($this->compileNoLimit());
        }
        if ($offset is nonnull && $offset > 0)
            $sql = $sql->then($this->compileOffset($offset));
        return $sql;
    }

    public function compileUnion(Sql $query, bool $all): Sql {
        return ($all ? Sql::raw(' UNION ALL ') : Sql::raw(' UNION '))
            ->then($this->wrapUnion($query));
    }

    protected function wrapUnion(Sql $sql): Sql {
        return $sql->parens();
    }

    // An aggregate over the whole union: Laravel's compileUnionAggregate().
    public function compileUnionAggregate(Sql $expression, Sql $union): Sql {
        return Sql::raw('SELECT ')->then($expression)
            ->then(Sql::raw(' AS stat_value FROM '))
            ->then($union->parens())
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier('temp_table'));
    }

    // The first $limit rows (after $offset) of each $partition group, in the
    // query's order, numbered with ROW_NUMBER() as Laravel's groupLimit()
    // does for eager-load limits.
    public function compileGroupLimit(
        SelectComponents $query,
        Sql $partition,
        int $limit,
    ): Sql {
        $offset = $query['offset'] ?? 0;
        if ($offset > 0) $limit += $offset;
        $query['columns'] = $query['columns']->then(
            $this->compileRowNumber($partition, $query['orders'] ?? vec[]),
        );
        $query['orders'] = vec[];
        $query['offset'] = 0;
        $row = Sql::identifier('laravel_row');
        $sql = Sql::raw('SELECT * FROM ')
            ->then($this->compileSelect($query)->parens())
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier('laravel_table'))
            ->then(Sql::raw(' WHERE '))
            ->then($row)
            ->then(Sql::raw(' <= '))
            ->then(Sql::integer($limit));
        if ($offset > 0)
            $sql = $sql->then(Sql::raw(' AND '))
                ->then($row)
                ->then(Sql::raw(' > '))
                ->then(Sql::integer($offset));
        return $sql->then(Sql::raw(' ORDER BY '))->then($row);
    }

    // ", ROW_NUMBER() OVER (PARTITION BY partition [ORDER BY ...]) AS
    // laravel_row", numbering each partition's rows for a group limit.
    protected function compileRowNumber(Sql $partition, vec<Sql> $orders): Sql {
        return Sql::raw(', ROW_NUMBER() OVER (PARTITION BY ')
            ->then($partition)
            ->then($this->compileOrders($orders))
            ->then(Sql::raw(') AS '))
            ->then(Sql::identifier('laravel_row'));
    }

    // "SELECT EXISTS(select) AS exists".
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileExists(Sql $select): Sql {
        return Sql::raw('SELECT ')
            ->then($this->compileExistsColumn($select))
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier('exists'));
    }

    // "EXISTS(select)", for a select column.
    public function compileExistsColumn(Sql $select): Sql {
        return Sql::raw('EXISTS')->then($select->parens());
    }

    // "INSERT INTO table (columns) VALUES (...), (...)"; every row lists the
    // same columns, as Laravel requires.
    public function compileInsert(
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $values,
    ): Sql {
        return
            $this->compileInsertWith(Sql::raw('INSERT INTO '), $table, $values);
    }

    public function compileInsertOrIgnore(
        string $_table,
        vec<dict<string, \HackCompat\Scalar>> $_values,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support inserting while ignoring errors.',
        );
    }

    public function compileInsertOrIgnoreReturning(
        string $_table,
        vec<dict<string, \HackCompat\Scalar>> $_values,
        vec<string> $_returning,
        ?vec<string> $_uniqueBy,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support insert or ignore with returning.',
        );
    }

    public function compileInsertGetId(
        string $table,
        dict<string, \HackCompat\Scalar> $values,
        ?string $sequence,
    ): Sql {
        return $this->compileInsert($table, vec[$values]);
    }

    // "INSERT INTO table (columns) <select>"; no columns inserts every column.
    public function compileInsertUsing(
        string $table,
        vec<string> $columns,
        Sql $query,
    ): Sql {
        return $this->compileInsertUsingWith(
            Sql::raw('INSERT INTO '),
            $table,
            $columns,
            $query,
        );
    }

    public function compileInsertOrIgnoreUsing(
        string $_table,
        vec<string> $_columns,
        Sql $_query,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support inserting while ignoring errors.',
        );
    }

    protected function compileInsertWith(
        Sql $keyword,
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $values,
    ): Sql {
        $sql = $keyword->then(Sql::identifier($table));
        $first = C\first($values);
        if ($first is null || C\is_empty($first))
            return $sql->then($this->compileDefaultValues());
        $columns = Vec\map(Vec\keys($first), $name ==> Sql::identifier($name));
        $rows = vec[];
        foreach ($values as $row) {
            $tuple = vec[];
            foreach ($first as $name => $_) {
                if (
                    !C\contains_key($row, $name) ||
                    C\count($row) !== C\count($first)
                )
                    throw new \InvalidArgumentException(
                        'Every inserted row must have the same columns.',
                    );
                $tuple[] = Sql::value($row[$name]);
            }
            $rows[] = Sql::join($tuple, Sql::raw(', '))->parens();
        }
        return $sql->then(Sql::raw(' '))
            ->then(Sql::join($columns, Sql::raw(', '))->parens())
            ->then(Sql::raw(' VALUES '))
            ->then(Sql::join($rows, Sql::raw(', ')));
    }

    // An insert of one row of column defaults.
    protected function compileDefaultValues(): Sql {
        return Sql::raw(' DEFAULT VALUES');
    }

    protected function compileInsertUsingWith(
        Sql $keyword,
        string $table,
        vec<string> $columns,
        Sql $query,
    ): Sql {
        $sql = $keyword->then(Sql::identifier($table));
        if (!C\is_empty($columns))
            $sql = $sql->then(Sql::raw(' '))
                ->then(
                    Sql::join(
                        Vec\map($columns, $column ==> Sql::identifier($column)),
                        Sql::raw(', '),
                    )->parens(),
                );
        return $sql->then(Sql::raw(' '))->then($query);
    }

    // "UPDATE table [joins] SET ... WHERE ...".
    public function compileUpdate(UpdateComponents $query): Sql {
        $table = Sql::identifier($query['table']);
        $columns = $this->compileUpdateColumns($query['values']);
        $where = $this->compileWheres($query['where']);
        return C\is_empty($query['joins'])
            ? $this->compileUpdateWithoutJoins($query, $table, $columns, $where)
            : $this->compileUpdateWithJoins($query, $table, $columns, $where);
    }

    // "column = ?, ..." for each new value.
    protected function compileUpdateColumns(
        dict<string, \HackCompat\Scalar> $values,
    ): Sql {
        invariant(!C\is_empty($values), 'An update needs at least one field');
        return Sql::join(
            Vec\map_with_key(
                $values,
                ($column, $value) ==> $this->wrap($column)
                    ->then(Sql::raw(' = '))
                    ->then($this->parameter($value)),
            ),
            Sql::raw(', '),
        );
    }

    protected function compileUpdateWithoutJoins(
        UpdateComponents $query,
        Sql $table,
        Sql $columns,
        Sql $where,
    ): Sql {
        return Sql::raw('UPDATE ')->then($table)
            ->then(Sql::raw(' SET '))
            ->then($columns)
            ->then($where);
    }

    protected function compileUpdateWithJoins(
        UpdateComponents $query,
        Sql $table,
        Sql $columns,
        Sql $where,
    ): Sql {
        return Sql::raw('UPDATE ')->then($table)
            ->then($this->compileJoins($query['joins']))
            ->then(Sql::raw(' SET '))
            ->then($columns)
            ->then($where);
    }

    // The bindings of an update: the joins', the new values, then the rest
    // but the select's, as Laravel orders them for execution.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prepareBindingsForUpdate(
        dict<string, vec<\HackCompat\Scalar>> $bindings,
        dict<string, \HackCompat\Scalar> $values,
    ): vec<\HackCompat\Scalar> {
        $prepared = $bindings['join'] ?? vec[];
        foreach ($values as $value)
            $prepared[] = $value;
        foreach ($bindings as $clause => $clauseBindings) {
            if ($clause === 'select' || $clause === 'join') continue;
            foreach ($clauseBindings as $binding)
                $prepared[] = $binding;
        }
        return $prepared;
    }

    // An insert that updates the $update columns of rows that conflict on
    // the $uniqueBy columns; engines without upserts throw, as in Laravel.
    // Model upserts go through \Hacklar\Writes, which also handles the
    // incoming-value columns.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileUpsert(
        string $_table,
        vec<dict<string, \HackCompat\Scalar>> $_values,
        vec<string> $_uniqueBy,
        vec<string> $_update,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support upserts.',
        );
    }

    // "DELETE FROM table WHERE ...", or with the joins, "DELETE alias FROM
    // table joins WHERE ...".
    public function compileDelete(DeleteComponents $query): Sql {
        $table =
            $this->compileTableAlias($query['table'], $query['alias'] ?? null);
        $where = $this->compileWheres($query['where']);
        return C\is_empty($query['joins'])
            ? $this->compileDeleteWithoutJoins($query, $table, $where)
            : $this->compileDeleteWithJoins($query, $table, $where);
    }

    protected function compileDeleteWithoutJoins(
        DeleteComponents $query,
        Sql $table,
        Sql $where,
    ): Sql {
        return Sql::raw('DELETE FROM ')->then($table)->then($where);
    }

    protected function compileDeleteWithJoins(
        DeleteComponents $query,
        Sql $table,
        Sql $where,
    ): Sql {
        return Sql::raw('DELETE ')
            ->then(Sql::identifier($query['alias'] ?? $query['table']))
            ->then(Sql::raw(' FROM '))
            ->then($table)
            ->then($this->compileJoins($query['joins']))
            ->then($where);
    }

    // The bindings of a delete: every clause's but the select's.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prepareBindingsForDelete(
        dict<string, vec<\HackCompat\Scalar>> $bindings,
    ): vec<\HackCompat\Scalar> {
        $prepared = vec[];
        foreach ($bindings as $clause => $clauseBindings) {
            if ($clause === 'select') continue;
            foreach ($clauseBindings as $binding)
                $prepared[] = $binding;
        }
        return $prepared;
    }

    public function compileWheres(Sql $predicate): Sql {
        return Sql::raw(' ')->then(
            $this->concatenateWhereClauses(false, vec[$predicate]),
        );
    }

    // Each condition with the AND or OR that joins it to the one before;
    // the first has none, as Laravel's removeLeadingBoolean() leaves it.
    public function compileWheresToArray(vec<(bool, Sql)> $wheres): vec<Sql> {
        return Vec\map_with_key(
            $wheres,
            ($index, $where) ==> $index === 0
                ? $where[1]
                : ($where[0] ? Sql::raw('OR ') : Sql::raw('AND '))
                    ->then($where[1]),
        );
    }

    // "WHERE conditions", or "ON conditions" for a join.
    protected function concatenateWhereClauses(bool $join, vec<Sql> $sql): Sql {
        return ($join ? Sql::raw('ON ') : Sql::raw('WHERE '))
            ->then($this->concatenate($sql));
    }

    // The non-empty segments separated by spaces.
    public function concatenate(vec<Sql> $segments): Sql {
        return Sql::join(
            Vec\filter($segments, $segment ==> $segment->text() !== ''),
            Sql::raw(' '),
        );
    }

    // Laravel's removeLeadingBoolean(): the text without its first "and "
    // or "or ".
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function removeLeadingBoolean(string $value): string {
        return \preg_replace('/and |or /i', '', $value, 1) as string;
    }

    public function whereRaw(Sql $sql): Sql {
        return $sql;
    }

    // "column operator value".
    public function whereBasic(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return $column->then(self::comparison($operator))->then($value);
    }

    // "column & value" and the other bitwise operators.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereBitwise(Sql $column, string $operator, Sql $value): Sql {
        return $column->then(self::bitwise($operator))->then($value);
    }

    public function whereBinary(Sql $_column, string $_value, bool $_not): Sql {
        throw new \RuntimeException(
            'This database engine does not support binary comparison operations.',
        );
    }

    // "column [NOT] LIKE value"; case-sensitive matching is driver-specific.
    public function whereLike(
        Sql $column,
        Sql $value,
        bool $not = false,
        bool $caseSensitive = false,
    ): Sql {
        if ($caseSensitive)
            throw new \RuntimeException(
                'This database engine does not support case sensitive like operations.',
            );
        return $column->then($not ? Sql::raw(' NOT LIKE ') : Sql::raw(' LIKE '))
            ->then($value);
    }

    // Equality that treats two NULLs as equal.
    public function whereNullSafeEquals(Sql $column, Sql $value): Sql {
        return $column->then(Sql::raw(' IS NOT DISTINCT FROM '))->then($value);
    }

    // "column IN (values)"; an empty list matches nothing.
    public function whereIn(Sql $column, vec<\HackCompat\Scalar> $values): Sql {
        if (C\is_empty($values)) return Sql::raw('0 = 1');
        return $column->then(Sql::raw(' IN '))
            ->then($this->parameterize($values)->parens());
    }

    // "column NOT IN (values)"; an empty list excludes nothing.
    public function whereNotIn(
        Sql $column,
        vec<\HackCompat\Scalar> $values,
    ): Sql {
        if (C\is_empty($values)) return Sql::raw('1 = 1');
        return $column->then(Sql::raw(' NOT IN '))
            ->then($this->parameterize($values)->parens());
    }

    // "column IN (1, 2)" with the integers inlined.
    public function whereInRaw(Sql $column, vec<int> $values): Sql {
        if (C\is_empty($values)) return Sql::raw('0 = 1');
        return $column->then(Sql::raw(' IN '))
            ->then(self::integers($values)->parens());
    }

    public function whereNotInRaw(Sql $column, vec<int> $values): Sql {
        if (C\is_empty($values)) return Sql::raw('1 = 1');
        return $column->then(Sql::raw(' NOT IN '))
            ->then(self::integers($values)->parens());
    }

    public function whereNull(Sql $column): Sql {
        return $column->then(Sql::raw(' IS NULL'));
    }

    public function whereNotNull(Sql $column): Sql {
        return $column->then(Sql::raw(' IS NOT NULL'));
    }

    // "column [NOT] BETWEEN min AND max".
    public function whereBetween(
        Sql $column,
        Sql $min,
        Sql $max,
        bool $not = false,
    ): Sql {
        return $column
            ->then($not ? Sql::raw(' NOT BETWEEN ') : Sql::raw(' BETWEEN '))
            ->then($min)
            ->then(Sql::raw(' AND '))
            ->then($max);
    }

    // "column [NOT] BETWEEN first AND second" over three columns.
    public function whereBetweenColumns(
        Sql $column,
        Sql $first,
        Sql $second,
        bool $not = false,
    ): Sql {
        return $this->whereBetween($column, $first, $second, $not);
    }

    // "value [NOT] BETWEEN first AND second" over two columns.
    public function whereValueBetween(
        Sql $value,
        Sql $first,
        Sql $second,
        bool $not = false,
    ): Sql {
        return $this->whereBetween($value, $first, $second, $not);
    }

    public function whereDate(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return
            $this->dateBasedWhere(DatePart::Date, $column, $operator, $value);
    }

    public function whereTime(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return
            $this->dateBasedWhere(DatePart::Time, $column, $operator, $value);
    }

    public function whereDay(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return $this->dateBasedWhere(DatePart::Day, $column, $operator, $value);
    }

    public function whereMonth(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return
            $this->dateBasedWhere(DatePart::Month, $column, $operator, $value);
    }

    public function whereYear(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return
            $this->dateBasedWhere(DatePart::Year, $column, $operator, $value);
    }

    // The date part of the column compared with the value.
    protected function dateBasedWhere(
        DatePart $type,
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return $this->compileDatePart($type, $column)
            ->then(self::comparison($operator))
            ->then($value);
    }

    // "first operator second" over two columns.
    public function whereColumn(
        Sql $first,
        \Hacklar\Comparison $operator,
        Sql $second,
    ): Sql {
        return $first->then(self::comparison($operator))->then($second);
    }

    // A nested group of conditions, in parentheses.
    public function whereNested(Sql $conditions): Sql {
        return $conditions->parens();
    }

    // "column operator (select)".
    public function whereSub(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $select,
    ): Sql {
        return $column->then(self::comparison($operator))
            ->then($select->parens());
    }

    public function whereExists(Sql $select): Sql {
        return Sql::raw('EXISTS ')->then($select->parens());
    }

    public function whereNotExists(Sql $select): Sql {
        return Sql::raw('NOT EXISTS ')->then($select->parens());
    }

    // "(columns) operator (values)".
    public function whereRowValues(
        vec<Sql> $columns,
        \Hacklar\Comparison $operator,
        vec<\HackCompat\Scalar> $values,
    ): Sql {
        return Sql::join($columns, Sql::raw(', '))->parens()
            ->then(self::comparison($operator))
            ->then($this->parameterize($values)->parens());
    }

    // "selector operator value" for a JSON boolean at a "column->path".
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereJsonBoolean(
        string $column,
        \Hacklar\Comparison $operator,
        bool $value,
    ): Sql {
        return $this->wrapJsonBooleanSelector($column)
            ->then(self::comparison($operator))
            ->then(
                $this->wrapJsonBooleanValue(
                    $value ? Sql::raw('true') : Sql::raw('false'),
                ),
            );
    }

    // [NOT] the document at the path contains every value.
    public function whereJsonContains(
        Sql $document,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $not = false,
    ): Sql {
        return $this->compileJsonContains($document, $path, $values, !$not);
    }

    // [NOT] the document at the path shares a value with the list.
    public function whereJsonOverlaps(
        Sql $document,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $not = false,
    ): Sql {
        return $this->compileJsonOverlaps($document, $path, $values, !$not);
    }

    // [NOT] the document has the path.
    public function whereJsonContainsKey(
        Sql $document,
        vec<arraykey> $path,
        bool $not = false,
    ): Sql {
        return $this->compileJsonContainsKey($document, $path, !$not);
    }

    // The length of the document's array at the path compared with $length.
    public function whereJsonLength(
        Sql $document,
        vec<arraykey> $path,
        \Hacklar\Comparison $operator,
        int $length,
    ): Sql {
        return $this->compileJsonLength($document, $path, $operator, $length);
    }

    // A JSON value as the driver compares it; MySQL casts it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileJsonValueCast(Sql $value): Sql {
        return $value;
    }

    // A value encoded for a JSON contains comparison.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prepareBindingForJsonContains(
        \Hacklar\JsonScalar $binding,
    ): \HackCompat\Scalar {
        return \json_encode($binding, \JSON_UNESCAPED_UNICODE) as string;
    }

    // MATCH ... AGAINST on MySQL; other engines throw.
    public function whereFullText(
        vec<Sql> $_columns,
        string $_value,
        bool $_booleanMode,
        bool $_expanded = false,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support fulltext search operations.',
        );
    }

    // A condition given as an expression.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereExpression(\HackCompat\Database\SqlValue $column): Sql {
        return $this->getValue($column);
    }

    // The cosine distance between the column and the bound vector.
    public function compileVectorDistanceExpression(
        Sql $column,
        Sql $_vector,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support vector distance queries.',
        );
    }

    public function supportsVectorDistance(): bool {
        return false;
    }

    protected function wrapJsonBooleanSelector(string $value): Sql {
        return $this->wrapJsonSelector($value);
    }

    protected function wrapJsonBooleanValue(Sql $value): Sql {
        return $value;
    }

    private static function comparison(\Hacklar\Comparison $operator): Sql {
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

    private static function bitwise(string $operator): Sql {
        switch ($operator) {
            case '&':
                return Sql::raw(' & ');
            case '|':
                return Sql::raw(' | ');
            case '^':
                return Sql::raw(' ^ ');
            case '<<':
                return Sql::raw(' << ');
            case '>>':
                return Sql::raw(' >> ');
            case '&~':
                return Sql::raw(' &~ ');
            default:
                throw new \InvalidArgumentException(
                    'Illegal bitwise operator ['.$operator.'].',
                );
        }
    }

    private static function integers(vec<int> $values): Sql {
        return Sql::join(
            Vec\map($values, $value ==> Sql::integer($value)),
            Sql::raw(', '),
        );
    }

    public function compileGroups(vec<Sql> $groups): Sql {
        if (C\is_empty($groups)) return Sql::raw('');
        return Sql::raw(' GROUP BY ')->then(Sql::join($groups, Sql::raw(', ')));
    }

    public function compileHavings(?Sql $havings): Sql {
        return $havings is null
            ? Sql::raw('')
            : Sql::raw(' HAVING ')->then($havings);
    }

    // One HAVING term after the first, with the AND or OR that joins it.
    public function compileHaving(bool $or, Sql $having): Sql {
        return ($or ? Sql::raw(' OR ') : Sql::raw(' AND '))->then($having);
    }

    // "column operator value".
    public function compileBasicHaving(
        Sql $column,
        \Hacklar\Comparison $operator,
        Sql $value,
    ): Sql {
        return $column->then(self::comparison($operator))->then($value);
    }

    public function compileHavingBetween(
        Sql $column,
        Sql $min,
        Sql $max,
        bool $not = false,
    ): Sql {
        return $this->whereBetween($column, $min, $max, $not);
    }

    public function compileHavingNull(Sql $column): Sql {
        return $column->then(Sql::raw(' IS NULL'));
    }

    public function compileHavingNotNull(Sql $column): Sql {
        return $column->then(Sql::raw(' IS NOT NULL'));
    }

    // "(column & value) != 0".
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileHavingBit(
        Sql $column,
        string $operator,
        Sql $value,
    ): Sql {
        return $column->then(self::bitwise($operator))
            ->then($value)
            ->parens()
            ->then(Sql::raw(' != 0'));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileHavingExpression(
        \HackCompat\Database\SqlValue $column,
    ): Sql {
        return $this->getValue($column);
    }

    public function compileNestedHavings(Sql $havings): Sql {
        return $havings->parens();
    }

    public function compileOrders(vec<Sql> $orders): Sql {
        if (C\is_empty($orders)) return Sql::raw('');
        return Sql::raw(' ORDER BY ')->then(Sql::join($orders, Sql::raw(', ')));
    }

    // Each order term: a column or expression with its direction, or a raw
    // order without one.
    public function compileOrdersToArray(
        vec<(Sql, ?\Hacklar\Direction)> $orders,
    ): vec<Sql> {
        return Vec\map(
            $orders,
            $order ==> $order[1] is null
                ? $order[0]
                : $order[0]->then(
                    $order[1] === \Hacklar\Direction::ASC
                        ? Sql::raw(' ASC')
                        : Sql::raw(' DESC'),
                ),
        );
    }

    // "CASE WHEN column = ? THEN 0 ... ELSE n END": orders rows by the
    // position of the column's value in the list.
    public function compileInOrderOf(
        Sql $column,
        vec<\HackCompat\Scalar> $values,
    ): Sql {
        $cases = Vec\map_with_key(
            $values,
            ($index, $value) ==> Sql::raw('WHEN ')->then($column)
                ->then(Sql::raw(' = '))
                ->then($this->parameter($value))
                ->then(Sql::raw(' THEN '))
                ->then(Sql::integer($index)),
        );
        return Sql::raw('CASE ')->then(Sql::join($cases, Sql::raw(' ')))
            ->then(Sql::raw(' ELSE '))
            ->then(Sql::integer(C\count($values)))
            ->then(Sql::raw(' END'));
    }

    public function compileLimit(int $limit): Sql {
        return Sql::raw(' LIMIT ')->then(Sql::value($limit));
    }

    // The LIMIT an OFFSET needs when the query has none.
    abstract protected function compileNoLimit(): Sql;

    public function compileOffset(int $offset): Sql {
        return Sql::raw(' OFFSET ')->then(Sql::value($offset));
    }

    // FOR UPDATE (true) or a shared lock (false); SQLite has neither.
    public function compileLock(?bool $_value): Sql {
        return Sql::raw('');
    }

    // Whether lockForNoKeyUpdate() locks as FOR UPDATE; only PostgreSQL has
    // FOR NO KEY UPDATE.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getNoKeyUpdateLock(): bool {
        return true;
    }

    // The query that counts the server's open connections, or null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileThreadCount(): ?Sql {
        return null;
    }

    public function compileRandom(?int $seed): Sql {
        invariant($seed is null, 'This engine cannot seed a random order');
        return Sql::raw('RANDOM()');
    }

    // One part of a stored date or time, formatted so both engines compare
    // it with a text value.
    abstract protected function compileDatePart(
        DatePart $part,
        Sql $column,
    ): Sql;

    public function compileJsonEquals(
        Sql $document,
        vec<arraykey> $path,
        \Hacklar\JsonScalar $expected,
    ): Sql {
        return \Hacklar\JsonQuery::eq(
            $this->dialect(),
            $document,
            $path,
            $expected,
        );
    }

    // The value at a JSON path compared with $value.
    public function compileJsonComparison(
        Sql $document,
        vec<arraykey> $path,
        \Hacklar\Comparison $comparison,
        \Hacklar\JsonScalar $value,
    ): Sql {
        return \Hacklar\JsonQuery::compare(
            $this->dialect(),
            $document,
            $path,
            $comparison,
            $value,
        );
    }

    // [NOT] the JSON path is missing or holds null.
    public function compileJsonNull(
        Sql $document,
        vec<arraykey> $path,
        bool $null = true,
    ): Sql {
        return \Hacklar\JsonQuery::isNull(
            $this->dialect(),
            $document,
            $path,
            $null,
        );
    }

    // The document with $value set at the JSON path, for an update.
    public function compileJsonSet(
        Sql $document,
        vec<arraykey> $path,
        \Hacklar\JsonScalar $value,
    ): Sql {
        return
            \Hacklar\JsonQuery::set($this->dialect(), $document, $path, $value);
    }

    public function compileJsonContainsKey(
        Sql $document,
        vec<arraykey> $path,
        bool $present = true,
    ): Sql {
        return \Hacklar\JsonQuery::hasKey(
            $this->dialect(),
            $document,
            $path,
            $present,
        );
    }

    public function compileJsonContains(
        Sql $document,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $present = true,
    ): Sql {
        return \Hacklar\JsonQuery::contains(
            $this->dialect(),
            $document,
            $path,
            $values,
            $present,
        );
    }

    public function compileJsonOverlaps(
        Sql $document,
        vec<arraykey> $path,
        vec<\Hacklar\JsonScalar> $values,
        bool $present = true,
    ): Sql {
        return \Hacklar\JsonQuery::overlaps(
            $this->dialect(),
            $document,
            $path,
            $values,
            $present,
        );
    }

    public function compileJsonLength(
        Sql $document,
        vec<arraykey> $path,
        \Hacklar\Comparison $comparison,
        int $length,
    ): Sql {
        return \Hacklar\JsonQuery::length(
            $this->dialect(),
            $document,
            $path,
            $comparison,
            $length,
        );
    }

    // The engine's plan for a query.
    public function compileExplain(Sql $query): Sql {
        return Sql::raw('EXPLAIN ')->then($query);
    }

    // Laravel's compileTruncate: the statements that remove every row of
    // a table (Laravel's sql => bindings pairs; each Sql holds its own).
    public function compileTruncate(string $table): vec<Sql> {
        return vec[Sql::raw('DELETE FROM ')->then(Sql::identifier($table))];
    }

    public function compileBeginTransaction(): Sql {
        return Sql::raw('BEGIN');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function supportsSavepoints(): bool {
        return true;
    }

    public function compileSavepoint(string $name): Sql {
        return Sql::raw('SAVEPOINT ')->then(Sql::identifier($name));
    }

    public function compileSavepointRollBack(string $name): Sql {
        return Sql::raw('ROLLBACK TO SAVEPOINT ')->then(Sql::identifier($name));
    }

    // The SQL with each ? placeholder outside quotes replaced by its
    // binding as a literal. Never execute the result.
    public function substituteBindingsIntoRawSql(
        string $sql,
        vec<\HackCompat\Scalar> $bindings,
    ): string {
        $out = '';
        $next = 0;
        $quote = null;
        $length = Str\length($sql);
        for ($i = 0; $i < $length; $i++) {
            $char = $sql[$i];
            if ($quote is nonnull) {
                if (
                    $char === '\\' &&
                    $this->backslashEscapes() &&
                    $i + 1 < $length
                ) {
                    $out .= $char.$sql[$i + 1];
                    $i++;
                    continue;
                }
                if ($char === $quote) $quote = null;
                $out .= $char;
            } else if ($char === "'" || $char === '`' || $char === '"') {
                $quote = $char;
                $out .= $char;
            } else if ($char === '?' && $next < C\count($bindings)) {
                $out .= $this->escape($bindings[$next]);
                $next++;
            } else {
                $out .= $char;
            }
        }
        return $out;
    }

    // Whether a backslash escapes the next character inside a quoted
    // literal, as in MySQL.
    protected function backslashEscapes(): bool {
        return false;
    }

    // A binding as a SQL literal, for raw SQL output.
    public function escape(\HackCompat\Scalar $value): string {
        if ($value is null) return 'NULL';
        if ($value is int || $value is float) return (string)$value;
        return "'".$this->escapeString($value)."'";
    }

    protected function escapeString(string $value): string {
        return Str\replace($value, "'", "''");
    }

    <<__Override>>
    protected function wrapJsonSelector(string $value): Sql {
        list($field, $path) = $this->wrapJsonFieldAndPath($value);
        return Sql::raw('json_extract(')
            ->then($field)
            ->then(Sql::raw(', '))
            ->then($path)
            ->then(Sql::raw(')'));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getOperators(): vec<string> {
        return $this->operators;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getBitwiseOperators(): vec<string> {
        return $this->bitwiseOperators;
    }

    // The index names of a hint, trimmed.
    protected static function hintedIndexes(IndexHint $hint): vec<string> {
        return Vec\map(Str\split($hint->index, ','), $i ==> Str\trim($i));
    }

    protected static function isForced(IndexHint $hint): bool {
        return $hint->type === IndexHintType::FORCE;
    }
}
