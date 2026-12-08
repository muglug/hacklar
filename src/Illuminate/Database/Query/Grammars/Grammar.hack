namespace Illuminate\Database\Query\Grammars;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\{DatePart, IndexHintType};
use type Illuminate\Database\Query\{IndexHint, JoinClause, JoinLateralClause};
use type Hacklar\Sql;

// The parts of an update, as compileUpdate() takes them.
type UpdateComponents = shape(
    'table' => string,
    'assignments' => Sql,
    'joins' => vec<Sql>,
    'where' => Sql,
    ?'limit' => ?int,
    // The query's select of its target rows' rowid, for engines that update
    // joined or limited rows by rowid.
    'rowids' => Sql,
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
 * Laravel's array-driven where<Type>() compilers are not ported.
 */
abstract class Grammar extends \Illuminate\Database\Grammar {
    use \Illuminate\Database\Concerns\CompilesJsonPaths;

    // The query grammar for a dialect.
    public static function for(\Hacklar\Dialect $dialect): Grammar {
        return $dialect === \Hacklar\Dialect::MYSQL
            ? new MySqlGrammar()
            : new SQLiteGrammar();
    }

    abstract public function dialect(): \Hacklar\Dialect;

    public function compileSelect(SelectComponents $query): Sql {
        $sql = $this->compileColumns(
            $query['columns'],
            $query['distinct'],
            $query['timeout'] ?? null,
        )
            ->then($query['from'])
            ->then($this->compileGroups($query['groups'] ?? vec[]))
            ->then($this->compileHavings($query['havings'] ?? null))
            ->then($this->compileOrders($query['orders'] ?? vec[]));
        $limit = $query['limit'] ?? null;
        $offset = $query['offset'] ?? 0;
        if ($limit is nonnull) {
            $sql = $sql->then($this->compileLimit($limit));
        } else if ($offset > 0) {
            $sql = $sql->then($this->compileNoLimit());
        }
        if ($offset > 0) $sql = $sql->then($this->compileOffset($offset));
        return $sql->then($this->compileLock($query['lock'] ?? null));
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
            : $sql->then(Sql::raw(' ON '))->then($conditions);
    }

    public function compileJoinLateral<TParent, TJoined>(
        JoinLateralClause<TParent, TJoined> $_join,
        Sql $_expression,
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
        $orders = $query['orders'] ?? vec[];
        $over = Sql::raw('PARTITION BY ')->then($partition);
        if (!C\is_empty($orders))
            $over = $over->then($this->compileOrders($orders));
        $query['columns'] = $query['columns']
            ->then(Sql::raw(', ROW_NUMBER() OVER ('))
            ->then($over)
            ->then(Sql::raw(') AS '))
            ->then(Sql::identifier('laravel_row'));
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
        ?string $_sequence = null,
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

    // "UPDATE table [joins] SET ... WHERE ... [LIMIT n]".
    public function compileUpdate(UpdateComponents $query): Sql {
        $joins = $query['joins'];
        $sql = Sql::raw('UPDATE ')->then(Sql::identifier($query['table']))
            ->then($this->compileJoins($joins))
            ->then(Sql::raw(' SET '))
            ->then($query['assignments'])
            ->then($this->compileWheres($query['where']));
        $limit = $query['limit'] ?? null;
        return $limit is null || !C\is_empty($joins)
            ? $sql
            : $sql->then($this->compileLimit($limit));
    }

    public function compileWheres(Sql $predicate): Sql {
        return Sql::raw(' WHERE ')->then($predicate);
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

    public function compileOrders(vec<Sql> $orders): Sql {
        if (C\is_empty($orders)) return Sql::raw('');
        return Sql::raw(' ORDER BY ')->then(Sql::join($orders, Sql::raw(', ')));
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

    public function compileRandom(?int $seed): Sql {
        invariant($seed is null, 'This engine cannot seed a random order');
        return Sql::raw('RANDOM()');
    }

    // Equality that treats two NULLs as equal.
    public function compileNullSafeEquals(Sql $column, Sql $value): Sql {
        return $column->then(Sql::raw(' IS '))->then($value);
    }

    // One part of a stored date or time, formatted so both engines compare
    // it with a text value.
    abstract public function compileDatePart(DatePart $part, Sql $column): Sql;

    public function compileFullText(
        vec<Sql> $_columns,
        string $_value,
        bool $_booleanMode,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support fulltext search operations.',
        );
    }

    public function compileBinaryComparison(
        Sql $_column,
        string $_value,
        bool $_not,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support binary comparison operations.',
        );
    }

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

    // Removes every row of a table.
    public function compileTruncate(string $table): Sql {
        return Sql::raw('DELETE FROM ')->then(Sql::identifier($table));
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

    // The index names of a hint, trimmed.
    protected static function hintedIndexes(IndexHint $hint): vec<string> {
        return Vec\map(Str\split($hint->index, ','), $i ==> Str\trim($i));
    }

    protected static function isForced(IndexHint $hint): bool {
        return $hint->type === IndexHintType::FORCE;
    }
}
