namespace Lara;

use namespace HH\Lib\{C, Math};

use type HH\EnumClass\Label;

abstract class ModelQuery<TFields, TRow> {
  abstract const string TABLE;
  abstract const vec<string> FIELDS;
  abstract protected function column<T>(
    Label<TFields, Column<T>> $key,
  ): Column<T>;
  abstract protected function hydrate(RawRow $row): TRow;

  private vec<Sql> $clauses = vec[];
  private dict<string, Sql> $orders = dict[];
  private ?int $take = null;
  private ?int $skip = null;
  private bool $locking = false;

  public function __construct(protected Executor $db) {}

  private function condition(Sql $clause): this {
    $next = clone $this;
    $next->clauses[] = $clause;
    return $next;
  }

  public function eq<T as Scalar>(
    Label<TFields, Column<T>> $key,
    T $value,
  ): this {
    return $this->condition(
      Sql::compare($this->column($key)->name(), Comparison::EQ, $value),
    );
  }

  public function notEq<T as Scalar>(
    Label<TFields, Column<T>> $key,
    T $value,
  ): this {
    return $this->condition(
      Sql::compare($this->column($key)->name(), Comparison::NE, $value),
    );
  }

  public function gt<T as Scalar>(
    Label<TFields, Column<T>> $key,
    T $value,
  ): this {
    return $this->condition(
      Sql::compare($this->column($key)->name(), Comparison::GT, $value),
    );
  }

  public function lt<T as Scalar>(
    Label<TFields, Column<T>> $key,
    T $value,
  ): this {
    return $this->condition(
      Sql::compare($this->column($key)->name(), Comparison::LT, $value),
    );
  }

  public function between<T as ?num>(
    Label<TFields, Column<T>> $key,
    T $low,
    T $high,
  ): this {
    invariant($low is nonnull && $high is nonnull, 'BETWEEN needs two bounds');
    return
      $this->condition(Sql::between($this->column($key)->name(), $low, $high));
  }

  public function like<T as ?string>(
    Label<TFields, Column<T>> $key,
    string $pattern,
  ): this {
    return $this->condition(Sql::like($this->column($key)->name(), $pattern));
  }

  public function whereIn<T as Scalar>(
    Label<TFields, Column<T>> $key,
    vec<T> $values,
  ): this {
    return $this->condition(Sql::inList($this->column($key)->name(), $values));
  }

  public function anyOf((function(this): this) $group): this {
    $empty = clone $this;
    $empty->clauses = vec[];
    $branch = $group($empty);
    return $this->condition(Sql::anyOf($branch->clauses));
  }

  public function orderBy<T>(
    Label<TFields, Column<T>> $key,
    Direction $direction = Direction::ASC,
  ): this {
    $next = clone $this;
    $name = $this->column($key)->name();
    $next->orders[$name] = Sql::identifier($name)->then(
      $direction === Direction::ASC ? Sql::raw(' ASC') : Sql::raw(' DESC'),
    );
    return $next;
  }

  protected function pageBy<T as arraykey>(
    Label<TFields, Column<T>> $key,
    ?T $cursor,
    int $size,
  ): this {
    invariant($size > 0, 'Page size must be positive');
    $page = clone $this;
    $page->orders = dict[];
    $page = $page->orderBy($key)->limit($size);
    return $cursor is null ? $page : $page->gt($key, $cursor);
  }

  public function limit(int $limit, int $offset = 0): this {
    invariant($limit >= 0 && $offset >= 0, 'Negative limit or offset');
    $next = clone $this;
    $next->take = $limit;
    $next->skip = $offset;
    return $next;
  }

  public function forUpdate(): this {
    invariant(
      $this->db is Transaction && $this->db->dialect() === Dialect::MYSQL,
      'FOR UPDATE requires a MySQL transaction',
    );
    $next = clone $this;
    $next->locking = true;
    return $next;
  }

  private function predicate(): Sql {
    return Sql::allOf($this->clauses);
  }

  private function fromWhere(): Sql {
    return Sql::raw(' FROM ')->then(Sql::identifier(static::TABLE))
      ->then(Sql::raw(' WHERE '))
      ->then($this->predicate());
  }

  private function select(Sql $columns): Sql {
    $sql = Sql::raw('SELECT ')->then($columns)->then($this->fromWhere());
    if (!C\is_empty($this->orders)) {
      $sql = $sql->then(Sql::raw(' ORDER BY '))
        ->then(Sql::join(vec($this->orders), Sql::raw(', ')));
    }
    if ($this->take is nonnull)
      $sql = $sql->then(Sql::raw(' LIMIT '))->then(Sql::value($this->take));
    if ($this->skip is nonnull && $this->skip > 0)
      $sql = $sql->then(Sql::raw(' OFFSET '))->then(Sql::value($this->skip));
    if ($this->locking) $sql = $sql->then(Sql::raw(' FOR UPDATE'));
    return $sql;
  }

  protected async function selectFields(
    vec<string> $names,
  ): Awaitable<vec<RawRow>> {
    $fields = vec[];
    foreach ($names as $name)
      $fields[] = Sql::identifier($name);
    $result = await $this->db
      ->execute($this->select(Sql::join($fields, Sql::raw(', '))));
    return $result['rows'];
  }

  public function toSql(): Sql {
    $fields = vec[];
    foreach (static::FIELDS as $name)
      $fields[] = Sql::identifier($name);
    return $this->select(Sql::join($fields, Sql::raw(', ')));
  }

  public async function get(): Awaitable<vec<TRow>> {
    $result = await $this->db->execute($this->toSql());
    $rows = vec[];
    foreach ($result['rows'] as $raw)
      $rows[] = $this->hydrate($raw);
    return $rows;
  }

  public async function first(): Awaitable<?TRow> {
    if ($this->take === 0) return null;
    $rows = await $this->limit(1, $this->skip ?? 0)->get();
    return $rows[0] ?? null;
  }

  public async function paginate(
    int $page,
    int $perPage,
  ): Awaitable<Page<TRow>> {
    invariant($page > 0 && $perPage > 0, 'Page and page size must be positive');
    invariant(
      $page - 1 <= Math\int_div(\PHP_INT_MAX, $perPage),
      'Page offset is too large',
    );
    $total = await $this->count();
    $rows = await $this->limit($perPage, ($page - 1) * $perPage)->get();
    return shape(
      'data' => $rows,
      'page' => $page,
      'per_page' => $perPage,
      'total' => $total,
      'last_page' => $total === 0 ? 1 : Math\int_div($total - 1, $perPage) + 1,
    );
  }

  public async function count(): Awaitable<int> {
    $r = await $this->db
      ->execute(Sql::raw('SELECT COUNT(*) AS n')->then($this->fromWhere()));
    return Value::integer($r['rows'][0]['n'] ?? null);
  }

  public async function pluck<T>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<vec<T>> {
    $column = $this->column($key);
    $result = await $this->db
      ->execute($this->select(Sql::identifier($column->name())));
    $values = vec[];
    foreach ($result['rows'] as $row)
      $values[] = $column->read($row);
    return $values;
  }

  private function requireFilteredWrite(): void {
    invariant(
      !C\is_empty($this->clauses),
      'A model update or delete needs a predicate',
    );
    invariant(
      C\is_empty($this->orders) && $this->take is null && !$this->locking,
      'A filtered write accepts predicates only',
    );
  }

  protected async function updateFields(
    dict<string, Scalar> $values,
  ): Awaitable<int> {
    $this->requireFilteredWrite();
    $sql = Sql::raw('UPDATE ')->then(Sql::identifier(static::TABLE))
      ->then(Sql::raw(' SET '))
      ->then(Writes::assignments($values))
      ->then(Sql::raw(' WHERE '))
      ->then($this->predicate());
    $r = await $this->db->execute($sql);
    return $r['affected'];
  }

  protected async function deleteRows(): Awaitable<int> {
    $this->requireFilteredWrite();
    $r = await $this->db->execute(Sql::raw('DELETE')->then($this->fromWhere()));
    return $r['affected'];
  }
}
