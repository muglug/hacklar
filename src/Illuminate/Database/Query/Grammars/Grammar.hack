namespace Illuminate\Database\Query\Grammars;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\{DatePart, IndexHintType};
use type Illuminate\Database\Query\{IndexHint, JoinClause};
use type Hacklar\Sql;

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

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileJoins(vec<JoinClause> $joins): Sql {
        return Sql::join(
            Vec\map($joins, $join ==> Sql::raw(' ')->then($join->toSql())),
            Sql::raw(''),
        );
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
