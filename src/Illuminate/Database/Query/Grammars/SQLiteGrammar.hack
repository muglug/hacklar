namespace Illuminate\Database\Query\Grammars;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HackCompat\Database\DatePart;
use type Illuminate\Database\Query\IndexHint;
use type Hacklar\Sql;

/**
 * Laravel's SQLite query grammar. SQLite has only INDEXED BY, for one
 * forced index, and ignores the other hints, as Laravel's does; it has no
 * locks or timeouts. BEGIN takes the connection's transaction_mode.
 * compileTruncate resets the table's AUTOINCREMENT sequence first, as
 * Laravel's does (see HackCompat\Database\TableTruncator).
 */
final class SQLiteGrammar extends Grammar {
    protected vec<string> $operators = vec[
        '=',
        '<',
        '>',
        '<=',
        '>=',
        '<>',
        '!=',
        'like',
        'not like',
        'ilike',
        '&',
        '|',
        '<<',
        '>>',
    ];

    public function __construct(
        private ?string $transactionMode = null,
        ?\Illuminate\Database\Connection $connection = null,
    ) {
        parent::__construct($connection);
    }

    <<__Override>>
    public function dialect(): \Hacklar\Dialect {
        return \Hacklar\Dialect::SQLITE;
    }

    <<__Override>>
    public function compileTruncate(string $table): vec<Sql> {
        return vec[
            Sql::raw('DELETE FROM sqlite_sequence WHERE name = ')
                ->then(Sql::value($table)),
            Sql::raw('DELETE FROM ')->then(Sql::identifier($table)),
        ];
    }

    <<__Override>>
    public function compileIndexHint(?IndexHint $indexHint): Sql {
        if ($indexHint is null) return Sql::raw('');
        $indexes = self::hintedIndexes($indexHint);
        if (
            !self::isForced($indexHint) ||
            C\count($indexes) > 1 ||
            Str\lowercase($indexes[0]) === 'primary'
        ) return Sql::raw('');
        return Sql::raw(' INDEXED BY ')->then(Sql::identifier($indexes[0]));
    }

    <<__Override>>
    protected function compileNoLimit(): Sql {
        return Sql::raw(' LIMIT -1');
    }

    <<__Override>>
    protected function compileDatePart(DatePart $part, Sql $column): Sql {
        switch ($part) {
            case DatePart::Date:
                $format = Sql::raw("strftime('%%Y-%%m-%%d', ");
                break;
            case DatePart::Time:
                $format = Sql::raw("strftime('%%H:%%M:%%S', ");
                break;
            case DatePart::Day:
                $format = Sql::raw("strftime('%%d', ");
                break;
            case DatePart::Month:
                $format = Sql::raw("strftime('%%m', ");
                break;
            case DatePart::Year:
                $format = Sql::raw("strftime('%%Y', ");
                break;
        }
        return $format->then($column)->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileExplain(Sql $query): Sql {
        return Sql::raw('EXPLAIN QUERY PLAN ')->then($query);
    }

    <<__Override>>
    public function compileBeginTransaction(): Sql {
        switch (Str\uppercase($this->transactionMode ?? '')) {
            case 'DEFERRED':
                return Sql::raw('BEGIN DEFERRED TRANSACTION');
            case 'IMMEDIATE':
                return Sql::raw('BEGIN IMMEDIATE TRANSACTION');
            case 'EXCLUSIVE':
                return Sql::raw('BEGIN EXCLUSIVE TRANSACTION');
            default:
                return Sql::raw('BEGIN');
        }
    }

    <<__Override>>
    protected function wrapUnion(Sql $sql): Sql {
        return Sql::raw('SELECT * FROM ')->then($sql->parens());
    }

    <<__Override>>
    public function compileInsertOrIgnore(
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $values,
    ): Sql {
        return $this->compileInsertWith(
            Sql::raw('INSERT OR IGNORE INTO '),
            $table,
            $values,
        );
    }

    <<__Override>>
    public function compileInsertOrIgnoreReturning(
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $values,
        vec<string> $returning,
        ?vec<string> $uniqueBy,
    ): Sql {
        $sql = $this->compileInsert($table, $values)
            ->then(Sql::raw(' ON CONFLICT '));
        if ($uniqueBy is nonnull)
            $sql = $sql->then($this->columnize($uniqueBy)->parens())
                ->then(Sql::raw(' '));
        return $sql->then(Sql::raw('DO NOTHING RETURNING '))
            ->then($this->columnize($returning));
    }

    <<__Override>>
    public function compileInsertOrIgnoreUsing(
        string $table,
        vec<string> $columns,
        Sql $query,
    ): Sql {
        return $this->compileInsertUsingWith(
            Sql::raw('INSERT OR IGNORE INTO '),
            $table,
            $columns,
            $query,
        );
    }

    // Equality that treats two NULLs as equal.
    <<__Override>>
    public function whereNullSafeEquals(Sql $column, Sql $value): Sql {
        return $column->then(Sql::raw(' IS '))->then($value);
    }

    // Case-sensitive matching uses GLOB; prepareWhereLikeBinding()
    // translates the LIKE pattern.
    <<__Override>>
    public function whereLike(
        Sql $column,
        Sql $value,
        bool $not = false,
        bool $caseSensitive = false,
    ): Sql {
        if (!$caseSensitive)
            return parent::whereLike($column, $value, $not, false);
        return $column->then($not ? Sql::raw(' NOT GLOB ') : Sql::raw(' GLOB '))
            ->then($value);
    }

    // A LIKE pattern as GLOB matches it, for case-sensitive matching.
    public function prepareWhereLikeBinding(
        string $value,
        bool $caseSensitive,
    ): string {
        return $caseSensitive
            ? Str\replace_every(
                $value,
                dict['*' => '[*]', '?' => '[?]', '%' => '*', '_' => '?'],
            )
            : $value;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function prepareBindingForJsonContains(
        \Hacklar\JsonScalar $binding,
    ): \HackCompat\Scalar {
        return $binding is bool ? ($binding ? 1 : 0) : $binding;
    }

    // SQLite has no UPDATE ... JOIN or UPDATE ... LIMIT, so joined or
    // limited updates select the target rows by rowid.
    <<__Override>>
    public function compileUpdate(UpdateComponents $query): Sql {
        if (
            !C\is_empty($query['joins']) || ($query['limit'] ?? null) is nonnull
        )
            return $this->compileUpdateWithJoinsOrLimit($query);
        return parent::compileUpdate($query);
    }

    protected function compileUpdateWithJoinsOrLimit(
        UpdateComponents $query,
    ): Sql {
        return Sql::raw('UPDATE ')->then(Sql::identifier($query['table']))
            ->then(Sql::raw(' SET '))
            ->then($this->compileUpdateColumns($query['values']))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::identifier('rowid'))
            ->then(Sql::raw(' IN '))
            ->then($query['rowids']->parens());
    }

    // "column = value", with every "column->path" key of one column merged
    // into one json_patch().
    <<__Override>>
    protected function compileUpdateColumns(
        dict<string, \HackCompat\Scalar> $values,
    ): Sql {
        invariant(!C\is_empty($values), 'An update needs at least one field');
        $groups = $this->groupJsonColumnsForUpdate($values);
        $columns = Vec\map_with_key(
            Dict\filter_keys($values, $key ==> !$this->isJsonSelector($key)),
            ($column, $value) ==> $this->wrap($column)
                ->then(Sql::raw(' = '))
                ->then($this->parameter($value)),
        );
        foreach ($groups as $column => $patch)
            $columns[] = $this->wrap($column)
                ->then(Sql::raw(' = '))
                ->then($this->compileJsonPatch($column, $patch));
        return Sql::join($columns, Sql::raw(', '));
    }

    // The "column->path" values grouped into one JSON object per column.
    protected function groupJsonColumnsForUpdate(
        dict<string, \HackCompat\Scalar> $values,
    ): dict<string, dict<string, mixed>> {
        $groups = dict[];
        foreach ($values as $key => $value) {
            if (!$this->isJsonSelector($key)) continue;
            $segments = Str\split($key, '->');
            $column = $segments[0];
            $groups[$column] = self::setPath(
                $groups[$column] ?? dict[],
                Vec\drop($segments, 1),
                $value,
            );
        }
        return $groups;
    }

    private static function setPath(
        dict<string, mixed> $object,
        vec<string> $path,
        mixed $value,
    ): dict<string, mixed> {
        $key = $path[0];
        if (C\count($path) === 1) {
            $object[$key] = $value;
            return $object;
        }
        $child = $object[$key] ?? dict[];
        $object[$key] = self::setPath(
            $child is dict<_, _>
                ? Dict\map_keys($child, $k ==> (string)$k)
                : dict[],
            Vec\drop($path, 1),
            $value,
        );
        return $object;
    }

    // "json_patch(ifnull(column, json('{}')), json(?))".
    protected function compileJsonPatch(
        string $column,
        dict<string, mixed> $value,
    ): Sql {
        return Sql::raw('json_patch(ifnull(')
            ->then($this->wrap($column))
            ->then(Sql::raw(", json('{}')), json("))
            ->then(Sql::value(\json_encode($value) as string))
            ->then(Sql::raw('))'));
    }

    // "INSERT ... ON CONFLICT (unique) DO UPDATE SET column = excluded.column".
    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function compileUpsert(
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $values,
        vec<string> $uniqueBy,
        vec<string> $update,
    ): Sql {
        return $this->compileInsert($table, $values)
            ->then(Sql::raw(' ON CONFLICT '))
            ->then($this->columnize($uniqueBy)->parens())
            ->then(Sql::raw(' DO UPDATE SET '))
            ->then(
                Sql::join(
                    Vec\map(
                        $update,
                        $column ==> $this->wrap($column)
                            ->then(Sql::raw(' = '))
                            ->then(Sql::column('excluded', $column)),
                    ),
                    Sql::raw(', '),
                ),
            );
    }

    // SQLite has no DELETE ... JOIN or DELETE ... LIMIT, so joined or
    // limited deletes select the target rows by rowid.
    <<__Override>>
    public function compileDelete(DeleteComponents $query): Sql {
        $rowids = $query['rowids'] ?? null;
        if (
            $rowids is nonnull &&
            (
                !C\is_empty($query['joins']) ||
                ($query['limit'] ?? null) is nonnull
            )
        )
            return
                $this->compileDeleteWithJoinsOrLimit($query['table'], $rowids);
        return parent::compileDelete($query);
    }

    protected function compileDeleteWithJoinsOrLimit(
        string $table,
        Sql $rowids,
    ): Sql {
        return Sql::raw('DELETE FROM ')->then(Sql::identifier($table))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::identifier('rowid'))
            ->then(Sql::raw(' IN '))
            ->then($rowids->parens());
    }
}
