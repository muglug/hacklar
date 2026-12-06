namespace Lara;

use namespace HH\Lib\C;

// Report queries can project fields from several tables into raw result rows.
final class SelectQuery {
  private vec<Sql> $joins = vec[];
  private vec<Sql> $where = vec[];
  private vec<Sql> $group = vec[];
  private vec<Sql> $having = vec[];
  private vec<Sql> $unions = vec[];
  private vec<Sql> $order = vec[];

  public function __construct(
    private string $table,
    private vec<Sql> $columns,
  ) {
    invariant(!C\is_empty($columns), 'Select at least one column');
  }
  public static function column(string $table, string $column): Sql {
    return Sql::identifier($table)->then(Sql::raw('.'))
      ->then(Sql::identifier($column));
  }
  public function join(string $table, Sql $on, bool $left = false): this {
    $copy = clone $this;
    $copy->joins[] = (
      $left ? Sql::raw(' LEFT JOIN ') : Sql::raw(' INNER JOIN ')
    )
      ->then(Sql::identifier($table))
      ->then(Sql::raw(' ON '))
      ->then($on);
    return $copy;
  }
  public function where(Sql $predicate): this {
    $copy = clone $this;
    $copy->where[] = $predicate->parens();
    return $copy;
  }
  public function groupBy(Sql $column): this {
    $copy = clone $this;
    $copy->group[] = $column;
    return $copy;
  }
  public function having(Sql $predicate): this {
    $copy = clone $this;
    $copy->having[] = $predicate->parens();
    return $copy;
  }
  public function union(SelectQuery $other, bool $all = false): this {
    $copy = clone $this;
    // A derived table preserves ordering and compound operations in the right operand.
    $copy->unions[] = (
      $all
        ? Sql::raw(' UNION ALL SELECT * FROM ')
        : Sql::raw(' UNION SELECT * FROM ')
    )
      ->then($other->toSql()->parens())
      ->then(Sql::raw(' AS union_rows'));
    return $copy;
  }
  public function orderBy(Sql $expression): this {
    $copy = clone $this;
    $copy->order[] = $expression;
    return $copy;
  }
  public function toSql(): Sql {
    $sql = Sql::raw('SELECT ')->then(Sql::join($this->columns, Sql::raw(', ')))
      ->then(Sql::raw(' FROM '))
      ->then(Sql::identifier($this->table));
    foreach ($this->joins as $join)
      $sql = $sql->then($join);
    if (!C\is_empty($this->where))
      $sql = $sql->then(Sql::raw(' WHERE '))->then(Sql::allOf($this->where));
    if (!C\is_empty($this->group))
      $sql = $sql->then(Sql::raw(' GROUP BY '))
        ->then(Sql::join($this->group, Sql::raw(', ')));
    if (!C\is_empty($this->having))
      $sql = $sql->then(Sql::raw(' HAVING '))->then(Sql::allOf($this->having));
    foreach ($this->unions as $union)
      $sql = $sql->then($union);
    if (!C\is_empty($this->order))
      $sql = $sql->then(Sql::raw(' ORDER BY '))
        ->then(Sql::join($this->order, Sql::raw(', ')));
    return $sql;
  }
  public async function get(Executor $db): Awaitable<vec<RawRow>> {
    $result = await ReadWriteConnection::read($db, $this->toSql());
    return $result['rows'];
  }
}
