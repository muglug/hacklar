namespace Illuminate\Database\Query\Grammars;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\{DatePart, IndexHintType};
use type Illuminate\Database\Query\{IndexHint, JoinLateralClause};
use type Hacklar\Sql;

// Laravel's MySQL query grammar.
<<__Sealed(MariaDbGrammar::class)>>
class MySqlGrammar extends Grammar {
    protected vec<string> $operators = vec['sounds like'];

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
    public function whereNullSafeEquals(Sql $column, Sql $value): Sql {
        return $column->then(Sql::raw(' <=> '))->then($value);
    }

    <<__Override>>
    protected function compileDatePart(DatePart $part, Sql $column): Sql {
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
    public function whereFullText(
        vec<Sql> $columns,
        string $value,
        bool $booleanMode,
        bool $expanded = false,
    ): Sql {
        return Sql::raw('MATCH (')
            ->then(Sql::join($columns, Sql::raw(', ')))
            ->then(Sql::raw(') AGAINST ('))
            ->then(Sql::value($value))
            ->then(
                $booleanMode
                    ? Sql::raw(' IN BOOLEAN MODE)')
                    : (
                        $expanded
                            ? Sql::raw(
                                ' IN NATURAL LANGUAGE MODE WITH QUERY EXPANSION)',
                            )
                            : Sql::raw(' IN NATURAL LANGUAGE MODE)')
                    ),
            );
    }

    // The case- and padding-sensitive "= binary" comparison.
    <<__Override>>
    public function whereBinary(Sql $column, string $value, bool $not): Sql {
        return $column
            ->then($not ? Sql::raw(' != binary ') : Sql::raw(' = binary '))
            ->then(Sql::value($value));
    }

    // "column [NOT] LIKE [BINARY] value".
    <<__Override>>
    public function whereLike(
        Sql $column,
        Sql $value,
        bool $not = false,
        bool $caseSensitive = false,
    ): Sql {
        return $column->then($not ? Sql::raw(' NOT LIKE ') : Sql::raw(' LIKE '))
            ->then($caseSensitive ? Sql::raw('BINARY ') : Sql::raw(''))
            ->then($value);
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function compileJsonValueCast(Sql $value): Sql {
        return Sql::raw('CAST(')->then($value)->then(Sql::raw(' AS JSON)'));
    }

    // Whether a group limit must use session variables: MySQL before
    // 8.0.11 has no window functions. Laravel reads the version from the
    // connection; it is fetched asynchronously here, so callers pass it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function useLegacyGroupLimit(
        string $serverVersion,
        bool $isMaria = false,
    ): bool {
        return !$isMaria && \version_compare($serverVersion, '8.0.11', '<');
    }

    // The group limit with session variables instead of ROW_NUMBER().
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function compileLegacyGroupLimit(
        SelectComponents $query,
        string $column,
        int $limit,
    ): Sql {
        $offset = $query['offset'] ?? 0;
        if ($offset > 0) $limit += $offset;
        $query['offset'] = 0;
        $wrapped = Sql::identifier($column);
        $query['orders'] = Vec\concat(
            vec[$wrapped->then(Sql::raw(' ASC'))],
            $query['orders'] ?? vec[],
        );
        $row = Sql::identifier('laravel_row');
        $sql = Sql::raw('SELECT ')
            ->then(Sql::column('laravel_table', '*'))
            ->then(Sql::raw(', @laravel_row := if(@laravel_group = '))
            ->then($wrapped)
            ->then(Sql::raw(', @laravel_row + 1, 1) AS '))
            ->then($row)
            ->then(Sql::raw(', @laravel_group := '))
            ->then($wrapped)
            ->then(Sql::raw(
                ' FROM (SELECT @laravel_row := 0, @laravel_group := 0) AS ',
            ))
            ->then(Sql::identifier('laravel_vars'))
            ->then(Sql::raw(', '))
            ->then($this->compileSelect($query)->parens())
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier('laravel_table'))
            ->then(Sql::raw(' HAVING '))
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

    // "column = value", or JSON_SET for a "column->path" key.
    <<__Override>>
    protected function compileUpdateColumns(
        dict<string, \HackCompat\Scalar> $values,
    ): Sql {
        invariant(!C\is_empty($values), 'An update needs at least one field');
        return Sql::join(
            Vec\map_with_key(
                $values,
                ($column, $value) ==> $this->isJsonSelector($column)
                    ? $this->compileJsonUpdateColumn($column, $value)
                    : $this->wrap($column)
                        ->then(Sql::raw(' = '))
                        ->then($this->parameter($value)),
            ),
            Sql::raw(', '),
        );
    }

    // "column = json_set(column, path, value)" for a "column->path" key.
    protected function compileJsonUpdateColumn(
        string $key,
        \HackCompat\Scalar $value,
    ): Sql {
        $sql = $this->parameter($value);
        list($field, $path) = $this->wrapJsonFieldAndPath($key);
        return $field->then(Sql::raw(' = json_set('))
            ->then($field)
            ->then(Sql::raw(', '))
            ->then($path)
            ->then(Sql::raw(', '))
            ->then($sql)
            ->then(Sql::raw(')'));
    }

    // MySQL updates with ORDER BY and LIMIT when there are no joins.
    <<__Override>>
    protected function compileUpdateWithoutJoins(
        UpdateComponents $query,
        Sql $table,
        Sql $columns,
        Sql $where,
    ): Sql {
        return
            parent::compileUpdateWithoutJoins($query, $table, $columns, $where)
                ->then($this->compileOrders($query['orders'] ?? vec[]))
                ->then($this->compileOptionalLimit($query['limit'] ?? null));
    }

    <<__Override>>
    protected function compileDeleteWithoutJoins(
        DeleteComponents $query,
        Sql $table,
        Sql $where,
    ): Sql {
        return parent::compileDeleteWithoutJoins($query, $table, $where)
            ->then($this->compileOrders($query['orders'] ?? vec[]))
            ->then($this->compileOptionalLimit($query['limit'] ?? null));
    }

    <<__Override>>
    protected function compileDeleteWithJoins(
        DeleteComponents $query,
        Sql $table,
        Sql $where,
    ): Sql {
        return parent::compileDeleteWithJoins($query, $table, $where)
            ->then($this->compileOrders($query['orders'] ?? vec[]))
            ->then($this->compileOptionalLimit($query['limit'] ?? null));
    }

    private function compileOptionalLimit(?int $limit): Sql {
        return $limit is null ? Sql::raw('') : $this->compileLimit($limit);
    }

    // "INSERT ... ON DUPLICATE KEY UPDATE column = VALUES(column)", or with
    // the connection's use_upsert_alias option, an aliased row.
    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function compileUpsert(
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $values,
        vec<string> $_uniqueBy,
        vec<string> $update,
    ): Sql {
        $alias = $this->connection?->getConfig('use_upsert_alias') === true;
        $sql = $this->compileInsert($table, $values);
        if ($alias) $sql = $sql->then(Sql::raw(' AS laravel_upsert_alias'));
        $columns = Vec\map(
            $update,
            $column ==> $alias
                ? $this->wrap($column)
                    ->then(Sql::raw(' = '))
                    ->then(Sql::column('laravel_upsert_alias', $column))
                : $this->wrap($column)
                    ->then(Sql::raw(' = VALUES('))
                    ->then($this->wrap($column))
                    ->then(Sql::raw(')')),
        );
        return $sql->then(Sql::raw(' ON DUPLICATE KEY UPDATE '))
            ->then(Sql::join($columns, Sql::raw(', ')));
    }

    <<__Override>>
    public function compileThreadCount(): ?Sql {
        // The async MySQL client rejects quoted literals in raw SQL, so the
        // variable name is bound.
        return Sql::raw('SELECT variable_value AS ')
            ->then(Sql::identifier('Value'))
            ->then(
                Sql::raw(
                    ' FROM performance_schema.session_status WHERE variable_name = ',
                ),
            )
            ->then(Sql::value('threads_connected'));
    }

    <<__Override>>
    protected function wrapJsonBooleanSelector(string $value): Sql {
        list($field, $path) = $this->wrapJsonFieldAndPath($value);
        return Sql::raw('json_extract(')
            ->then($field)
            ->then(Sql::raw(', '))
            ->then($path)
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileTruncate(string $table): vec<Sql> {
        return vec[Sql::raw('TRUNCATE TABLE ')->then(Sql::identifier($table))];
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
