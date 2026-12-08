namespace Illuminate\Database\Query\Grammars;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Database\{DatePart, IndexHintType};
use type Illuminate\Database\Query\{IndexHint, JoinLateralClause};
use type Hacklar\Sql;

// Laravel's MySQL query grammar.
<<__Sealed(MariaDbGrammar::class)>>
class MySqlGrammar extends Grammar {
    <<__Override>>
    public function dialect(): \Hacklar\Dialect {
        return \Hacklar\Dialect::MYSQL;
    }

    // SELECT with the optimizer's execution time hint for a timeout.
    <<__Override>>
    protected function compileSelectKeyword(?int $timeout): Sql {
        if ($timeout is null) return Sql::raw('SELECT ');
        return Sql::raw('SELECT /*+ MAX_EXECUTION_TIME(')
            ->then(Sql::integer($timeout * 1000))
            ->then(Sql::raw(') */ '));
    }

    // USE, FORCE or IGNORE INDEX with a comma-separated list.
    <<__Override>>
    public function compileIndexHint(?IndexHint $indexHint): Sql {
        if ($indexHint is null) return Sql::raw('');
        $list = Sql::join(
            Vec\map(
                self::hintedIndexes($indexHint),
                $i ==> Sql::identifier($i),
            ),
            Sql::raw(', '),
        )->parens();
        switch ($indexHint->type) {
            case IndexHintType::USE:
                return Sql::raw(' USE INDEX ')->then($list);
            case IndexHintType::FORCE:
                return Sql::raw(' FORCE INDEX ')->then($list);
            case IndexHintType::IGNORE:
                return Sql::raw(' IGNORE INDEX ')->then($list);
        }
    }

    <<__Override>>
    protected function compileNoLimit(): Sql {
        return Sql::raw(' LIMIT 18446744073709551615');
    }

    <<__Override>>
    public function compileLock(?bool $value): Sql {
        if ($value is null) return Sql::raw('');
        return
            $value ? Sql::raw(' FOR UPDATE') : Sql::raw(' LOCK IN SHARE MODE');
    }

    <<__Override>>
    public function compileRandom(?int $seed): Sql {
        return $seed is null
            ? Sql::raw('RAND()')
            : Sql::raw('RAND(')->then(Sql::value($seed))->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileNullSafeEquals(Sql $column, Sql $value): Sql {
        return $column->then(Sql::raw(' <=> '))->then($value);
    }

    <<__Override>>
    public function compileDatePart(DatePart $part, Sql $column): Sql {
        $field = $column->parens();
        switch ($part) {
            case DatePart::Date:
                return Sql::raw('DATE')->then($field);
            case DatePart::Time:
                // TIME() of a text column keeps microseconds, which a plain
                // HH:MM:SS value would not match.
                return Sql::raw('TIME_FORMAT(')
                    ->then($column)
                    ->then(Sql::raw(','))
                    ->then(Sql::value('%H:%i:%s'))
                    ->then(Sql::raw(')'));
            case DatePart::Day:
                return Sql::raw('DAY')->then($field);
            case DatePart::Month:
                return Sql::raw('MONTH')->then($field);
            case DatePart::Year:
                return Sql::raw('YEAR')->then($field);
        }
    }

    // MATCH ... AGAINST over FULLTEXT-indexed columns.
    <<__Override>>
    public function compileFullText(
        vec<Sql> $columns,
        string $value,
        bool $booleanMode,
    ): Sql {
        return Sql::raw('MATCH (')
            ->then(Sql::join($columns, Sql::raw(', ')))
            ->then(Sql::raw(') AGAINST ('))
            ->then(Sql::value($value))
            ->then(
                $booleanMode
                    ? Sql::raw(' IN BOOLEAN MODE)')
                    : Sql::raw(' IN NATURAL LANGUAGE MODE)'),
            );
    }

    // The case- and padding-sensitive "= binary" comparison.
    <<__Override>>
    public function compileBinaryComparison(
        Sql $column,
        string $value,
        bool $not,
    ): Sql {
        return $column
            ->then($not ? Sql::raw(' != binary ') : Sql::raw(' = binary '))
            ->then(Sql::value($value));
    }

    <<__Override>>
    public function compileTruncate(string $table): Sql {
        return Sql::raw('TRUNCATE TABLE ')->then(Sql::identifier($table));
    }

    <<__Override>>
    protected function backslashEscapes(): bool {
        return true;
    }

    <<__Override>>
    protected function escapeString(string $value): string {
        return Str\replace(parent::escapeString($value), '\\', '\\\\');
    }

    <<__Override>>
    protected function wrapJsonSelector(string $value): Sql {
        list($field, $path) = $this->wrapJsonFieldAndPath($value);
        return Sql::raw('json_unquote(json_extract(')
            ->then($field)
            ->then(Sql::raw(', '))
            ->then($path)
            ->then(Sql::raw('))'));
    }

    <<__Override>>
    public function compileJoinLateral<TParent, TJoined>(
        JoinLateralClause<TParent, TJoined> $join,
        Sql $expression,
    ): Sql {
        return ($join->type === 'left' ? Sql::raw('LEFT') : Sql::raw('INNER'))
            ->then(Sql::raw(' JOIN LATERAL '))
            ->then($expression)
            ->then(Sql::raw(' ON TRUE'));
    }

    <<__Override>>
    protected function supportsStraightJoins(): bool {
        return true;
    }

    <<__Override>>
    protected function compileDefaultValues(): Sql {
        return Sql::raw(' () VALUES ()');
    }

    <<__Override>>
    public function compileInsertOrIgnore(
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $values,
    ): Sql {
        return $this->compileInsertWith(
            Sql::raw('INSERT IGNORE INTO '),
            $table,
            $values,
        );
    }

    <<__Override>>
    public function compileInsertOrIgnoreUsing(
        string $table,
        vec<string> $columns,
        Sql $query,
    ): Sql {
        return $this->compileInsertUsingWith(
            Sql::raw('INSERT IGNORE INTO '),
            $table,
            $columns,
            $query,
        );
    }
}
