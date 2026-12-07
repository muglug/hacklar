namespace Illuminate\Database\Query;

use namespace HH\Lib\C;
// Report queries can project fields from several tables into raw result rows.
final class Builder {
    private vec<\Hacklar\Sql> $joins = vec[];
    private vec<\Hacklar\Sql> $where = vec[];
    private vec<\Hacklar\Sql> $group = vec[];
    private vec<\Hacklar\Sql> $having = vec[];
    private vec<\Hacklar\Sql> $unions = vec[];
    private vec<\Hacklar\Sql> $order = vec[];

    public function __construct(
        private string $table,
        private vec<\Hacklar\Sql> $columns,
    ) {
        invariant(!C\is_empty($columns), 'Select at least one column');
    }
    public static function column(string $table, string $column): \Hacklar\Sql {
        return \Hacklar\Sql::identifier($table)->then(\Hacklar\Sql::raw('.'))
            ->then(\Hacklar\Sql::identifier($column));
    }
    public function join(
        string $table,
        \Hacklar\Sql $on,
        bool $left = false,
    ): this {
        $copy = $this;
        $copy->joins[] = (
            $left
                ? \Hacklar\Sql::raw(' LEFT JOIN ')
                : \Hacklar\Sql::raw(' INNER JOIN ')
        )
            ->then(\Hacklar\Sql::identifier($table))
            ->then(\Hacklar\Sql::raw(' ON '))
            ->then($on);
        return $copy;
    }
    public function where(\Hacklar\Sql $predicate): this {
        $copy = $this;
        $copy->where[] = $predicate->parens();
        return $copy;
    }
    public function groupBy(\Hacklar\Sql $column): this {
        $copy = $this;
        $copy->group[] = $column;
        return $copy;
    }
    public function having(\Hacklar\Sql $predicate): this {
        $copy = $this;
        $copy->having[] = $predicate->parens();
        return $copy;
    }
    public function union(
        \Illuminate\Database\Query\Builder $other,
        bool $all = false,
    ): this {
        $copy = $this;
        // A derived table preserves ordering and compound operations in the right operand.
        $copy->unions[] = (
            $all
                ? \Hacklar\Sql::raw(' UNION ALL SELECT * FROM ')
                : \Hacklar\Sql::raw(' UNION SELECT * FROM ')
        )
            ->then($other->toSql()->parens())
            ->then(\Hacklar\Sql::raw(' AS union_rows'));
        return $copy;
    }
    public function orderBy(\Hacklar\Sql $expression): this {
        $copy = $this;
        $copy->order[] = $expression;
        return $copy;
    }
    public function toSql(): \Hacklar\Sql {
        $sql = \Hacklar\Sql::raw('SELECT ')
            ->then(\Hacklar\Sql::join($this->columns, \Hacklar\Sql::raw(', ')))
            ->then(\Hacklar\Sql::raw(' FROM '))
            ->then(\Hacklar\Sql::identifier($this->table));
        foreach ($this->joins as $join)
            $sql = $sql->then($join);
        if (!C\is_empty($this->where))
            $sql = $sql->then(\Hacklar\Sql::raw(' WHERE '))
                ->then(\Hacklar\Sql::allOf($this->where));
        if (!C\is_empty($this->group))
            $sql = $sql->then(\Hacklar\Sql::raw(' GROUP BY '))
                ->then(
                    \Hacklar\Sql::join($this->group, \Hacklar\Sql::raw(', ')),
                );
        if (!C\is_empty($this->having))
            $sql = $sql->then(\Hacklar\Sql::raw(' HAVING '))
                ->then(\Hacklar\Sql::allOf($this->having));
        foreach ($this->unions as $union)
            $sql = $sql->then($union);
        if (!C\is_empty($this->order))
            $sql = $sql->then(\Hacklar\Sql::raw(' ORDER BY '))
                ->then(
                    \Hacklar\Sql::join($this->order, \Hacklar\Sql::raw(', ')),
                );
        return $sql;
    }
    public async function get(
        \Hacklar\Executor $db,
    ): Awaitable<vec<\Hacklar\RawRow>> {
        $result = await \Hacklar\ReadWriteConnection::read($db, $this->toSql());
        return $result['rows'];
    }
}
