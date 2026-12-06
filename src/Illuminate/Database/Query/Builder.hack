namespace Illuminate\Database\Query;

use namespace HH\Lib\C;
// Report queries can project fields from several tables into raw result rows.
final class Builder {
    private vec<\Lara\Sql> $joins = vec[];
    private vec<\Lara\Sql> $where = vec[];
    private vec<\Lara\Sql> $group = vec[];
    private vec<\Lara\Sql> $having = vec[];
    private vec<\Lara\Sql> $unions = vec[];
    private vec<\Lara\Sql> $order = vec[];

    public function __construct(
        private string $table,
        private vec<\Lara\Sql> $columns,
    ) {
        invariant(!C\is_empty($columns), 'Select at least one column');
    }
    public static function column(string $table, string $column): \Lara\Sql {
        return \Lara\Sql::identifier($table)->then(\Lara\Sql::raw('.'))
            ->then(\Lara\Sql::identifier($column));
    }
    public function join(
        string $table,
        \Lara\Sql $on,
        bool $left = false,
    ): this {
        $copy = $this;
        $copy->joins[] = (
            $left
                ? \Lara\Sql::raw(' LEFT JOIN ')
                : \Lara\Sql::raw(' INNER JOIN ')
        )
            ->then(\Lara\Sql::identifier($table))
            ->then(\Lara\Sql::raw(' ON '))
            ->then($on);
        return $copy;
    }
    public function where(\Lara\Sql $predicate): this {
        $copy = $this;
        $copy->where[] = $predicate->parens();
        return $copy;
    }
    public function groupBy(\Lara\Sql $column): this {
        $copy = $this;
        $copy->group[] = $column;
        return $copy;
    }
    public function having(\Lara\Sql $predicate): this {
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
                ? \Lara\Sql::raw(' UNION ALL SELECT * FROM ')
                : \Lara\Sql::raw(' UNION SELECT * FROM ')
        )
            ->then($other->toSql()->parens())
            ->then(\Lara\Sql::raw(' AS union_rows'));
        return $copy;
    }
    public function orderBy(\Lara\Sql $expression): this {
        $copy = $this;
        $copy->order[] = $expression;
        return $copy;
    }
    public function toSql(): \Lara\Sql {
        $sql = \Lara\Sql::raw('SELECT ')
            ->then(\Lara\Sql::join($this->columns, \Lara\Sql::raw(', ')))
            ->then(\Lara\Sql::raw(' FROM '))
            ->then(\Lara\Sql::identifier($this->table));
        foreach ($this->joins as $join)
            $sql = $sql->then($join);
        if (!C\is_empty($this->where))
            $sql = $sql->then(\Lara\Sql::raw(' WHERE '))
                ->then(\Lara\Sql::allOf($this->where));
        if (!C\is_empty($this->group))
            $sql = $sql->then(\Lara\Sql::raw(' GROUP BY '))
                ->then(\Lara\Sql::join($this->group, \Lara\Sql::raw(', ')));
        if (!C\is_empty($this->having))
            $sql = $sql->then(\Lara\Sql::raw(' HAVING '))
                ->then(\Lara\Sql::allOf($this->having));
        foreach ($this->unions as $union)
            $sql = $sql->then($union);
        if (!C\is_empty($this->order))
            $sql = $sql->then(\Lara\Sql::raw(' ORDER BY '))
                ->then(\Lara\Sql::join($this->order, \Lara\Sql::raw(', ')));
        return $sql;
    }
    public async function get(
        \Lara\Executor $db,
    ): Awaitable<vec<\Lara\RawRow>> {
        $result = await \Lara\ReadWriteConnection::read($db, $this->toSql());
        return $result['rows'];
    }
}
