namespace Lara;

use type HH\EnumClass\Label;

enum Direction: string {
  ASC = 'ASC';
  DESC = 'DESC';
}

abstract class NamedColumn {
  abstract public function name(): string;
}

// Invariance ties the value parameter of a predicate to this exact column.
final class Column<T> extends NamedColumn {
  public function __construct(
    private string $field,
    private (function(mixed): T) $decode,
  )[write_props] {}
  public function name(): string {
    return $this->field;
  }
  public function read(RawRow $row): T {
    invariant(\array_key_exists($this->field, $row), 'Missing database field %s', $this->field);
    return ($this->decode)($row[$this->field]);
  }
}

abstract final class Value {
  public static function scalar(mixed $v): Scalar {
    if ($v is null || $v is arraykey || $v is float) return $v;
    throw new \InvalidArgumentException('Expected a scalar field');
  }

  public static function integer(mixed $v)[]: int {
    if ($v is int) return $v;
    invariant($v is string && (string)(int)$v === $v, 'Invalid integer returned by database');
    return (int)$v;
  }

  public static function decimalFloat(mixed $v)[]: float {
    invariant($v is num || ($v is string && \is_numeric($v)), 'Invalid float returned by database');
    return (float)$v;
  }
}

type Page<TRow> = shape(
  'data' => vec<TRow>,
  'page' => int,
  'per_page' => int,
  'total' => int,
  'last_page' => int,
);

abstract class ModelQuery<TFields, TRow> {
  abstract const string TABLE;
  abstract const vec<string> FIELDS;
  abstract protected function column<T>(Label<TFields, Column<T>> $key): Column<T>;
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

  public function eq<T as Scalar>(Label<TFields, Column<T>> $key, T $value): this {
    return $this->condition(Sql::compare($this->column($key)->name(), Comparison::EQ, $value));
  }

  public function notEq<T as Scalar>(Label<TFields, Column<T>> $key, T $value): this {
    return $this->condition(Sql::compare($this->column($key)->name(), Comparison::NE, $value));
  }

  public function gt<T as Scalar>(Label<TFields, Column<T>> $key, T $value): this {
    return $this->condition(Sql::compare($this->column($key)->name(), Comparison::GT, $value));
  }

  public function lt<T as Scalar>(Label<TFields, Column<T>> $key, T $value): this {
    return $this->condition(Sql::compare($this->column($key)->name(), Comparison::LT, $value));
  }

  public function between<T as ?num>(Label<TFields, Column<T>> $key, T $low, T $high): this {
    invariant($low is nonnull && $high is nonnull, 'BETWEEN needs two bounds');
    return $this->condition(Sql::between($this->column($key)->name(), $low, $high));
  }

  public function like<T as ?string>(Label<TFields, Column<T>> $key, string $pattern): this {
    return $this->condition(Sql::like($this->column($key)->name(), $pattern));
  }

  public function whereIn<T as Scalar>(Label<TFields, Column<T>> $key, vec<T> $values): this {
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
    if (\count($this->orders) > 0) {
      $sql =
        $sql->then(Sql::raw(' ORDER BY '))->then(Sql::join(vec($this->orders), Sql::raw(', ')));
    }
    if ($this->take is nonnull)
      $sql = $sql->then(Sql::raw(' LIMIT '))->then(Sql::value($this->take));
    if ($this->skip is nonnull && $this->skip > 0)
      $sql = $sql->then(Sql::raw(' OFFSET '))->then(Sql::value($this->skip));
    if ($this->locking) $sql = $sql->then(Sql::raw(' FOR UPDATE'));
    return $sql;
  }

  protected async function selectFields(vec<string> $names): Awaitable<vec<RawRow>> {
    $fields = vec[];
    foreach ($names as $name)
      $fields[] = Sql::identifier($name);
    $result = await $this->db->execute($this->select(Sql::join($fields, Sql::raw(', '))));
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

  public async function paginate(int $page, int $perPage): Awaitable<Page<TRow>> {
    invariant($page > 0 && $perPage > 0, 'Page and page size must be positive');
    invariant($page - 1 <= \intdiv(\PHP_INT_MAX, $perPage), 'Page offset is too large');
    $total = await $this->count();
    $rows = await $this->limit($perPage, ($page - 1) * $perPage)->get();
    return shape(
      'data' => $rows,
      'page' => $page,
      'per_page' => $perPage,
      'total' => $total,
      'last_page' => $total === 0 ? 1 : \intdiv($total - 1, $perPage) + 1,
    );
  }

  public async function count(): Awaitable<int> {
    $r = await $this->db->execute(Sql::raw('SELECT COUNT(*) AS n')->then($this->fromWhere()));
    return Value::integer($r['rows'][0]['n'] ?? null);
  }

  public async function pluck<T>(Label<TFields, Column<T>> $key): Awaitable<vec<T>> {
    $column = $this->column($key);
    $result = await $this->db->execute($this->select(Sql::identifier($column->name())));
    $values = vec[];
    foreach ($result['rows'] as $row)
      $values[] = $column->read($row);
    return $values;
  }

  private function requireFilteredWrite(): void {
    invariant(\count($this->clauses) > 0, 'A model update or delete needs a predicate');
    invariant(
      \count($this->orders) === 0 && $this->take is null && !$this->locking,
      'A filtered write accepts predicates only',
    );
  }

  protected async function updateFields(dict<string, Scalar> $values): Awaitable<int> {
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

abstract final class Writes {
  public static function fields(
    dict<arraykey, mixed> $shape,
    vec<string> $allowed,
  ): dict<string, Scalar> {
    $values = dict[];
    foreach ($allowed as $field) {
      if (\array_key_exists($field, $shape)) $values[$field] = Value::scalar($shape[$field]);
    }
    invariant(\count($values) === \count($shape), 'Unexpected field in model write');
    return $values;
  }

  public static function assignments(dict<string, Scalar> $values): Sql {
    invariant(\count($values) > 0, 'An update needs at least one field');
    $parts = vec[];
    foreach ($values as $name => $value) {
      $parts[] = Sql::identifier($name)->then(Sql::raw(' = '))->then(Sql::value($value));
    }
    return Sql::join($parts, Sql::raw(', '));
  }

  public static async function insert(
    Executor $db,
    string $table,
    vec<dict<string, Scalar>> $rows,
    ?dict<string, Scalar> $onConflict = null,
  ): Awaitable<int> {
    if (\count($rows) === 0) return 0;
    $first = $rows[0];
    $columns = vec[];
    foreach ($first as $name => $_)
      $columns[] = Sql::identifier($name);
    $sql = Sql::raw('INSERT INTO ')->then(Sql::identifier($table));
    if (\count($columns) === 0) {
      invariant(\count($rows) === 1, 'Default-only inserts require one row');
      $sql = $sql->then(
        $db->dialect() === Dialect::SQLITE
          ? Sql::raw(' DEFAULT VALUES')
          : Sql::raw(' () VALUES ()'),
      );
    } else {
      $groups = vec[];
      foreach ($rows as $row) {
        invariant(\count($row) === \count($first), 'Bulk insert rows have different fields');
        $tuple = vec[];
        foreach ($first as $name => $_) {
          invariant(\array_key_exists($name, $row), 'Bulk insert row is missing %s', (string)$name);
          $tuple[] = Sql::value($row[$name]);
        }
        $groups[] = Sql::join($tuple, Sql::raw(', '))->parens();
      }
      $sql = $sql->then(Sql::raw(' '))
        ->then(Sql::join($columns, Sql::raw(', '))->parens())
        ->then(Sql::raw(' VALUES '))
        ->then(Sql::join($groups, Sql::raw(', ')));
    }
    if ($onConflict is nonnull) {
      $sql = $sql->then(
        $db->dialect() === Dialect::SQLITE
          ? Sql::raw(' ON CONFLICT DO UPDATE SET ')
          : Sql::raw(' ON DUPLICATE KEY UPDATE '),
      )
        ->then(self::assignments($onConflict));
    }
    $result = await $db->execute($sql);
    return $result['affected'];
  }
}
