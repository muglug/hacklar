namespace Illuminate\Database;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Contracts\Database\Query\Expression;
use type Hacklar\Sql;

// A column, table or index name, or a raw expression standing in for one.
case type GrammarValue = string | Expression;

/**
 * Laravel's base grammar. Wrapping returns checked \Hacklar\Sql fragments
 * instead of strings: identifiers go through Sql::identifier, which quotes
 * them for each driver (the SQL text shows backticks for both MySQL and
 * SQLite, which both accept them) and accepts only plain names. A grammar
 * is built without a connection, so the table prefix is set on the grammar.
 * JSON selectors ("column->path") are not wrapped.
 */
abstract class Grammar {
    protected string $tablePrefix = '';

    public function wrapArray(vec<GrammarValue> $values): vec<Sql> {
        return Vec\map($values, $value ==> $this->wrap($value));
    }

    public function wrapTable(
        GrammarValue $table,
        ?string $prefix = null,
    ): Sql {
        if ($table is Expression) return $this->getValue($table);
        $prefix ??= $this->tablePrefix;
        if (Regex\matches($table, re'/\s+as\s+/i'))
            return $this->wrapAliasedTable($table, $prefix);
        if (Str\contains($table, '.')) {
            $segments = Str\split($table, '.');
            $last = C\count($segments) - 1;
            $segments[$last] = $prefix.$segments[$last];
            return Sql::join(
                Vec\map($segments, $segment ==> $this->wrapValue($segment)),
                Sql::raw('.'),
            );
        }
        return $this->wrapValue($prefix.$table);
    }

    public function wrap(GrammarValue $value): Sql {
        if ($value is Expression) return $this->getValue($value);
        if (Regex\matches($value, re'/\s+as\s+/i'))
            return $this->wrapAliasedValue($value);
        if ($this->isJsonSelector($value))
            return $this->wrapJsonSelector($value);
        return $this->wrapSegments(Str\split($value, '.'));
    }

    protected function wrapAliasedValue(string $value): Sql {
        $segments = Regex\split($value, re'/\s+as\s+/i');
        return $this->wrap($segments[0])
            ->then(Sql::raw(' as '))
            ->then($this->wrapValue($segments[1]));
    }

    protected function wrapAliasedTable(
        string $value,
        ?string $prefix = null,
    ): Sql {
        $segments = Regex\split($value, re'/\s+as\s+/i');
        $prefix ??= $this->tablePrefix;
        return $this->wrapTable($segments[0], $prefix)
            ->then(Sql::raw(' as '))
            ->then($this->wrapValue($prefix.$segments[1]));
    }

    protected function wrapSegments(vec<string> $segments): Sql {
        $count = C\count($segments);
        return Sql::join(
            Vec\map_with_key(
                $segments,
                ($key, $segment) ==> $key === 0 && $count > 1
                    ? $this->wrapTable($segment)
                    : $this->wrapValue($segment),
            ),
            Sql::raw('.'),
        );
    }

    protected function wrapValue(string $value): Sql {
        return $value === '*' ? Sql::raw('*') : Sql::identifier($value);
    }

    protected function wrapJsonSelector(string $_value): Sql {
        throw new \RuntimeException(
            'This database engine does not support JSON operations.',
        );
    }

    protected function isJsonSelector(string $value): bool {
        return Str\contains($value, '->');
    }

    public function columnize(vec<GrammarValue> $columns): Sql {
        return Sql::join($this->wrapArray($columns), Sql::raw(', '));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function parameterize(vec<mixed> $values): Sql {
        return Sql::join(
            Vec\map($values, $value ==> $this->parameter($value)),
            Sql::raw(', '),
        );
    }

    // A bound placeholder for a value, or the expression itself.
    public function parameter(mixed $value): Sql {
        if ($value is Expression) return $this->getValue($value);
        return Sql::value(\Hacklar\Value::scalar($value));
    }

    // Quoted string literals, comma-separated for a list.
    public function quoteString(
        \HackCompat\Database\QuotedStrings $value,
    ): Sql {
        if ($value is string) return Sql::literal($value);
        return Sql::join(
            Vec\map($value, $item ==> Sql::literal($item)),
            Sql::raw(', '),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isExpression(mixed $value): bool {
        return $value is Expression;
    }

    public function getValue(\HackCompat\Database\SqlValue $expression): Sql {
        return $expression is Expression
            ? $expression->getValue($this)
            : $expression;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDateFormat(): string {
        return 'Y-m-d H:i:s';
    }

    public function getTablePrefix(): string {
        return $this->tablePrefix;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setTablePrefix(string $prefix): this {
        $this->tablePrefix = $prefix;
        return $this;
    }
}
