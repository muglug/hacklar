namespace Hacklar;

use namespace HH\Lib\{C, Regex, SQL, Str};
// Keep the native query tree and the PDO placeholder list in step.
final class Sql {
    private function __construct(
        private string $text,
        private vec<\HackCompat\Scalar> $bindings,
        private SQL\Query $mysql,
    ) {}

    public function text(): string {
        return $this->text;
    }
    public function bindings(): vec<\HackCompat\Scalar> {
        return $this->bindings;
    }
    public function mysql(): SQL\Query {
        return $this->mysql;
    }

    public static function raw(\HackCompat\SqlLiteral $literal): \Hacklar\Sql {
        // The public format-string parameter already enforces a literal at the call site.
        /* HH_FIXME[4027] Forward the checked format to the native constructor. */
        $query = new SQL\Query($literal);
        return
            new \Hacklar\Sql(Str\replace($literal, '%%', '%'), vec[], $query);
    }

    // A table-qualified column.
    public static function column(string $table, string $column): \Hacklar\Sql {
        return self::identifier($table)->then(self::raw('.'))
            ->then(self::identifier($column));
    }

    private static function quotedIdentifier(string $name): string {
        invariant(
            Regex\matches($name, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
            'Invalid SQL identifier %s',
            $name,
        );
        return '`'.$name.'`';
    }

    // An integer written into the statement, for positions that cannot take
    // a bound parameter such as optimizer hints.
    public static function integer(int $value): \Hacklar\Sql {
        return new \Hacklar\Sql(
            (string)$value,
            vec[],
            new SQL\Query('%d', $value),
        );
    }

    public static function identifier(string $name): \Hacklar\Sql {
        return new \Hacklar\Sql(
            self::quotedIdentifier($name),
            vec[],
            new SQL\Query('%C', $name),
        );
    }

    private static function mysqlValue(\HackCompat\Scalar $value): SQL\Query {
        if ($value is string) return new SQL\Query('%s', $value);
        if ($value is int) return new SQL\Query('%d', $value);
        if ($value is float && \is_finite($value))
            return new SQL\Query('%f', $value);
        if ($value is null) return new SQL\Query('NULL');
        throw new \InvalidArgumentException('Expected a scalar database value');
    }

    // A quoted string literal written into the statement, for positions
    // that cannot take a bound parameter, such as DDL defaults and comments.
    public static function literal(string $value): \Hacklar\Sql {
        return new \Hacklar\Sql(
            "'".Str\replace($value, "'", "''")."'",
            vec[],
            new SQL\Query('%s', $value),
        );
    }

    // SQL text read back from an SQLite schema dump this application wrote
    // with Illuminate\Database\Schema\SqliteSchemaState. Never pass
    // request input or other untrusted text: it runs as written. Native
    // MySQL queries are built only from literal formats, so the statement
    // has no MySQL form and fails there with a syntax error.
    public static function fromSqliteSchemaDump(
        string $statement,
    ): \Hacklar\Sql {
        return new \Hacklar\Sql(
            $statement,
            vec[],
            new SQL\Query('SQLITE SCHEMA DUMP STATEMENT'),
        );
    }

    public static function value(\HackCompat\Scalar $value): \Hacklar\Sql {
        return new \Hacklar\Sql('?', vec[$value], self::mysqlValue($value));
    }

    public static function compare(
        string $column,
        \Hacklar\Comparison $op,
        \HackCompat\Scalar $value,
    ): \Hacklar\Sql {
        $field = self::quotedIdentifier($column);
        switch ($op) {
            case \Hacklar\Comparison::EQ:
                if ($value is null)
                    return new \Hacklar\Sql(
                        $field.' IS NULL',
                        vec[],
                        new SQL\Query('%C IS NULL', $column),
                    );
                $query = $value is string
                    ? new SQL\Query('%C = %s', $column, $value)
                    : new SQL\Query(
                        '%C = %Q',
                        $column,
                        self::mysqlValue($value),
                    );
                break;
            case \Hacklar\Comparison::NE:
                if ($value is null)
                    return new \Hacklar\Sql(
                        $field.' IS NOT NULL',
                        vec[],
                        new SQL\Query('%C IS NOT NULL', $column),
                    );
                $query = new SQL\Query(
                    '%C <> %Q',
                    $column,
                    self::mysqlValue($value),
                );
                break;
            case \Hacklar\Comparison::GT:
                $query =
                    new SQL\Query('%C > %Q', $column, self::mysqlValue($value));
                break;
            case \Hacklar\Comparison::LT:
                $query =
                    new SQL\Query('%C < %Q', $column, self::mysqlValue($value));
                break;
            case \Hacklar\Comparison::GTE:
                $query = new SQL\Query(
                    '%C >= %Q',
                    $column,
                    self::mysqlValue($value),
                );
                break;
            case \Hacklar\Comparison::LTE:
                $query = new SQL\Query(
                    '%C <= %Q',
                    $column,
                    self::mysqlValue($value),
                );
                break;
        }
        return
            new \Hacklar\Sql($field.' '.(string)$op.' ?', vec[$value], $query);
    }

    public static function like(string $column, string $pattern): \Hacklar\Sql {
        return new \Hacklar\Sql(
            self::quotedIdentifier($column).' LIKE ?',
            vec[$pattern],
            new SQL\Query('%C LIKE %s', $column, $pattern),
        );
    }

    public static function between(
        string $column,
        num $low,
        num $high,
    ): \Hacklar\Sql {
        $lower = \Hacklar\Value::scalar($low);
        $upper = \Hacklar\Value::scalar($high);
        return new \Hacklar\Sql(
            self::quotedIdentifier($column).' BETWEEN ? AND ?',
            vec[$lower, $upper],
            new SQL\Query(
                '%C BETWEEN %Q AND %Q',
                $column,
                self::mysqlValue($lower),
                self::mysqlValue($upper),
            ),
        );
    }

    public static function inList(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): \Hacklar\Sql {
        $field = self::quotedIdentifier($column);
        if (C\is_empty($values)) {
            return new \Hacklar\Sql(
                $field.' IN (NULL)',
                vec[],
                new SQL\Query('%C IN (NULL)', $column),
            );
        }
        $items = vec[];
        foreach ($values as $v)
            $items[] = self::value($v);
        $list = self::join(
            $items,
            new \Hacklar\Sql(', ', vec[], new SQL\Query(', ')),
        );
        return new \Hacklar\Sql(
            $field.' IN ('.$list->text.')',
            $list->bindings,
            new SQL\Query('%C IN (%Q)', $column, $list->mysql),
        );
    }

    public static function allOf(vec<\Hacklar\Sql> $clauses): \Hacklar\Sql {
        if (C\is_empty($clauses))
            return new \Hacklar\Sql('1 = 1', vec[], new SQL\Query('1 = 1'));
        return self::join(
            $clauses,
            new \Hacklar\Sql(' AND ', vec[], new SQL\Query(' AND ')),
        );
    }

    public static function anyOf(vec<\Hacklar\Sql> $clauses): \Hacklar\Sql {
        invariant(
            !C\is_empty($clauses),
            'Expected at least one grouped predicate',
        );
        return self::join(
            $clauses,
            new \Hacklar\Sql(' OR ', vec[], new SQL\Query(' OR ')),
        )
            ->parens();
    }

    public function then(\Hacklar\Sql $next): \Hacklar\Sql {
        $values = $this->bindings;
        foreach ($next->bindings as $v)
            $values[] = $v;
        return new \Hacklar\Sql(
            $this->text.$next->text,
            $values,
            new SQL\Query('%Q%Q', $this->mysql, $next->mysql),
        );
    }

    public function parens(): \Hacklar\Sql {
        return new \Hacklar\Sql(
            '('.$this->text.')',
            $this->bindings,
            new SQL\Query('(%Q)', $this->mysql),
        );
    }

    public static function join(
        vec<\Hacklar\Sql> $parts,
        \Hacklar\Sql $separator,
    ): \Hacklar\Sql {
        if (C\is_empty($parts)) return self::raw('');
        // A balanced tree keeps large IN lists and bulk inserts shallow in MySQL.
        while (C\count($parts) > 1) {
            $level = vec[];
            for ($i = 0; $i < C\count($parts); $i += 2) {
                $part = $parts[$i];
                if ($i + 1 < C\count($parts))
                    $part = $part->then($separator)->then($parts[$i + 1]);
                $level[] = $part;
            }
            $parts = $level;
        }
        return $parts[0];
    }
}
