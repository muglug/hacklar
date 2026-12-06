namespace Lara;

use namespace HH\Lib\{C, Regex, SQL, Str};
// Keep the native query tree and the PDO placeholder list in step.
final class Sql {
    private function __construct(
        private string $text,
        private vec<\Lara\Scalar> $bindings,
        private SQL\Query $mysql,
    ) {}

    public function text(): string {
        return $this->text;
    }
    public function bindings(): vec<\Lara\Scalar> {
        return $this->bindings;
    }
    public function mysql(): SQL\Query {
        return $this->mysql;
    }

    public static function raw(\Lara\SqlLiteral $literal): \Lara\Sql {
        // The public format-string parameter already enforces a literal at the call site.
        /* HH_FIXME[4027] Forward the checked format to the native constructor. */
        $query = new SQL\Query($literal);
        return new \Lara\Sql(Str\replace($literal, '%%', '%'), vec[], $query);
    }

    private static function quotedIdentifier(string $name): string {
        invariant(
            Regex\matches($name, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
            'Invalid SQL identifier %s',
            $name,
        );
        return '`'.$name.'`';
    }

    public static function identifier(string $name): \Lara\Sql {
        return new \Lara\Sql(
            self::quotedIdentifier($name),
            vec[],
            new SQL\Query('%C', $name),
        );
    }

    private static function mysqlValue(\Lara\Scalar $value): SQL\Query {
        if ($value is string) return new SQL\Query('%s', $value);
        if ($value is int) return new SQL\Query('%d', $value);
        if ($value is float && \is_finite($value))
            return new SQL\Query('%f', $value);
        if ($value is null) return new SQL\Query('NULL');
        throw new \InvalidArgumentException('Expected a scalar database value');
    }

    public static function value(\Lara\Scalar $value): \Lara\Sql {
        return new \Lara\Sql('?', vec[$value], self::mysqlValue($value));
    }

    public static function compare(
        string $column,
        \Lara\Comparison $op,
        \Lara\Scalar $value,
    ): \Lara\Sql {
        $field = self::quotedIdentifier($column);
        switch ($op) {
            case \Lara\Comparison::EQ:
                if ($value is null)
                    return new \Lara\Sql(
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
            case \Lara\Comparison::NE:
                if ($value is null)
                    return new \Lara\Sql(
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
            case \Lara\Comparison::GT:
                $query =
                    new SQL\Query('%C > %Q', $column, self::mysqlValue($value));
                break;
            case \Lara\Comparison::LT:
                $query =
                    new SQL\Query('%C < %Q', $column, self::mysqlValue($value));
                break;
        }
        return new \Lara\Sql($field.' '.(string)$op.' ?', vec[$value], $query);
    }

    public static function like(string $column, string $pattern): \Lara\Sql {
        return new \Lara\Sql(
            self::quotedIdentifier($column).' LIKE ?',
            vec[$pattern],
            new SQL\Query('%C LIKE %s', $column, $pattern),
        );
    }

    public static function between(
        string $column,
        num $low,
        num $high,
    ): \Lara\Sql {
        $lower = \Lara\Value::scalar($low);
        $upper = \Lara\Value::scalar($high);
        return new \Lara\Sql(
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
        vec<\Lara\Scalar> $values,
    ): \Lara\Sql {
        $field = self::quotedIdentifier($column);
        if (C\is_empty($values)) {
            return new \Lara\Sql(
                $field.' IN (NULL)',
                vec[],
                new SQL\Query('%C IN (NULL)', $column),
            );
        }
        $items = vec[];
        foreach ($values as $v)
            $items[] = self::value($v);
        $list =
            self::join($items, new \Lara\Sql(', ', vec[], new SQL\Query(', ')));
        return new \Lara\Sql(
            $field.' IN ('.$list->text.')',
            $list->bindings,
            new SQL\Query('%C IN (%Q)', $column, $list->mysql),
        );
    }

    public static function allOf(vec<\Lara\Sql> $clauses): \Lara\Sql {
        if (C\is_empty($clauses))
            return new \Lara\Sql('1 = 1', vec[], new SQL\Query('1 = 1'));
        return self::join(
            $clauses,
            new \Lara\Sql(' AND ', vec[], new SQL\Query(' AND ')),
        );
    }

    public static function anyOf(vec<\Lara\Sql> $clauses): \Lara\Sql {
        invariant(
            !C\is_empty($clauses),
            'Expected at least one grouped predicate',
        );
        return self::join(
            $clauses,
            new \Lara\Sql(' OR ', vec[], new SQL\Query(' OR ')),
        )
            ->parens();
    }

    public function then(\Lara\Sql $next): \Lara\Sql {
        $values = $this->bindings;
        foreach ($next->bindings as $v)
            $values[] = $v;
        return new \Lara\Sql(
            $this->text.$next->text,
            $values,
            new SQL\Query('%Q%Q', $this->mysql, $next->mysql),
        );
    }

    public function parens(): \Lara\Sql {
        return new \Lara\Sql(
            '('.$this->text.')',
            $this->bindings,
            new SQL\Query('(%Q)', $this->mysql),
        );
    }

    public static function join(
        vec<\Lara\Sql> $parts,
        \Lara\Sql $separator,
    ): \Lara\Sql {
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
