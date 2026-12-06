namespace Lara;

use namespace HH\Lib\{C, Math, Str};

use type HH\EnumClass\Label;

abstract class ModelQuery<TFields, TRow> {
  abstract const string TABLE;
  abstract const vec<string> FIELDS;
  abstract protected function column<T>(
    Label<TFields, Column<T>> $key,
  ): Column<T>;
  abstract protected function hydrate(RawRow $row): TRow;

  private vec<Sql> $clauses = vec[];
  private dict<string, Direction> $orders = dict[];
  private dict<string, Sql> $orderExpressions = dict[];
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

  private function document<T as ?string>(Label<TFields, Column<T>> $key): Sql {
    return SelectQuery::column(static::TABLE, $this->column($key)->name());
  }

  public function whereJsonEq<T as ?string>(
    Label<TFields, Column<T>> $key,
    vec<arraykey> $path,
    JsonScalar $expected,
  ): this {
    return $this->condition(JsonQuery::eq(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $expected,
    ));
  }

  public function whereJsonIn<T as ?string>(
    Label<TFields, Column<T>> $key,
    vec<arraykey> $path,
    vec<JsonScalar> $values,
  ): this {
    $document = $this->document($key);
    $dialect = $this->db->dialect();
    return $this->condition(Sql::anyOf(
      \HH\Lib\Vec\map(
        $values,
        $value ==> JsonQuery::eq($dialect, $document, $path, $value),
      ),
    ));
  }

  public function whereJsonHasKey<T as ?string>(
    Label<TFields, Column<T>> $key,
    vec<arraykey> $path,
    bool $present = true,
  ): this {
    return $this->condition(JsonQuery::hasKey(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $present,
    ));
  }

  public function whereJsonContains<T as ?string>(
    Label<TFields, Column<T>> $key,
    vec<arraykey> $path,
    vec<JsonScalar> $values,
    bool $present = true,
  ): this {
    return $this->condition(JsonQuery::contains(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $values,
      $present,
    ));
  }

  public function whereJsonLength<T as ?string>(
    Label<TFields, Column<T>> $key,
    vec<arraykey> $path,
    Comparison $comparison,
    int $length,
  ): this {
    return $this->condition(JsonQuery::length(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $comparison,
      $length,
    ));
  }

  public async function pluckJson<T as ?string>(
    Label<TFields, Column<T>> $key,
    vec<arraykey> $path,
  ): Awaitable<vec<mixed>> {
    $projection =
      JsonQuery::projection($this->db->dialect(), $this->document($key), $path)
        ->then(Sql::raw(' AS lara_json_value'));
    $result =
      await ReadWriteConnection::read($this->db, $this->select($projection));
    $values = vec[];
    foreach ($result['rows'] as $row) {
      $json = $row['lara_json_value'] ?? null;
      $values[] = $json is null
        ? null
        : \json_decode($json as string, true, 512, \JSON_FB_HACK_ARRAYS);
    }
    return $values;
  }

  protected function searchColumns(vec<string> $columns, string $terms): this {
    $query = $this;
    foreach (Str\split(Str\trim($terms), ' ') as $term) {
      if ($term === '') continue;
      $escaped = Str\replace(
        Str\replace(Str\replace($term, '!', '!!'), '%', '!%'),
        '_',
        '!_',
      );
      $matches = vec[];
      foreach ($columns as $column) {
        $matches[] = Sql::like($column, '%'.$escaped.'%')
          ->then(Sql::raw(' ESCAPE '))
          ->then(Sql::value('!'));
      }
      $query = $query->condition(Sql::anyOf($matches));
    }
    return $query;
  }

  public function whereIn<T as Scalar>(
    Label<TFields, Column<T>> $key,
    vec<T> $values,
  ): this {
    return $this->condition(Sql::inList($this->column($key)->name(), $values));
  }

  public function whereInQuery<T as Scalar>(
    Label<TFields, Column<T>> $key,
    SelectQuery $query,
  ): this {
    return $this->whereInSubquery($key, $query->toSql());
  }

  protected function whereInSubquery<T as Scalar>(
    Label<TFields, Column<T>> $key,
    Sql $query,
  ): this {
    return $this->condition(
      Sql::identifier($this->column($key)->name())->then(Sql::raw(' IN '))
        ->then($query->parens()),
    );
  }

  public function relatedKeys<T as Scalar>(
    Label<TFields, Column<T>> $key,
  ): Sql {
    invariant(!$this->locking, 'A related-model predicate cannot lock rows');
    $selected = $this->select(Sql::identifier($this->column($key)->name()));
    // MySQL requires a derived table if a subquery used by IN has a LIMIT.
    return $this->take is null
      ? $selected
      : Sql::raw('SELECT * FROM ')->then($selected->parens())
        ->then(Sql::raw(' AS related_keys'));
  }

  public function anyOf((function(this): this) $group): this {
    return $this->condition(Sql::anyOf($this->grouped($group)));
  }

  protected function allOf((function(this): this) $group): this {
    return $this->condition(Sql::allOf($this->grouped($group)));
  }

  protected function negate((function(this): this) $group): this {
    return $this->condition(
      Sql::raw('NOT COALESCE(')->then(Sql::allOf($this->grouped($group)))
        ->then(Sql::raw(', 0)')),
    );
  }

  private function grouped((function(this): this) $group): vec<Sql> {
    $empty = clone $this;
    $empty->clauses = vec[];
    return $group($empty)->clauses;
  }

  public function orderBy<T>(
    Label<TFields, Column<T>> $key,
    Direction $direction = Direction::ASC,
  ): this {
    $next = clone $this;
    $name = $this->column($key)->name();
    $next->orders[$name] = $direction;
    return $next;
  }

  public function orderByJson<T as ?string>(
    Label<TFields, Column<T>> $key,
    vec<arraykey> $path,
    Direction $direction = Direction::ASC,
  ): this {
    $next = clone $this;
    $name = $this->column($key)->name().'->'.(\json_encode($path) as string);
    $next->orders[$name] = $direction;
    $next->orderExpressions[$name] =
      JsonQuery::scalar($this->document($key), $path);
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
    $page->orderExpressions = dict[];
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
        ->then($this->orderSql());
    }
    if ($this->take is nonnull)
      $sql = $sql->then(Sql::raw(' LIMIT '))->then(Sql::value($this->take));
    if ($this->skip is nonnull && $this->skip > 0)
      $sql = $sql->then(Sql::raw(' OFFSET '))->then(Sql::value($this->skip));
    if ($this->locking) $sql = $sql->then(Sql::raw(' FOR UPDATE'));
    return $sql;
  }

  private function orderSql(): Sql {
    $orders = vec[];
    foreach ($this->orders as $column => $direction)
      $orders[] =
        ($this->orderExpressions[$column] ?? Sql::identifier($column))->then(
          $direction === Direction::ASC ? Sql::raw(' ASC') : Sql::raw(' DESC'),
        );
    return Sql::join($orders, Sql::raw(', '));
  }

  protected async function selectFields(
    vec<string> $names,
  ): Awaitable<vec<RawRow>> {
    $fields = vec[];
    foreach ($names as $name)
      $fields[] = Sql::identifier($name);
    $result = await ReadWriteConnection::read(
      $this->db,
      $this->select(Sql::join($fields, Sql::raw(', '))),
    );
    return $result['rows'];
  }

  public function toSql(): Sql {
    $fields = vec[];
    foreach (static::FIELDS as $name)
      $fields[] = Sql::identifier($name);
    return $this->select(Sql::join($fields, Sql::raw(', ')));
  }

  public async function get(): Awaitable<vec<TRow>> {
    $result = await ReadWriteConnection::read($this->db, $this->toSql());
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

  public async function firstPerGroup<T>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<vec<TRow>> {
    invariant(
      !C\is_empty($this->orders) && $this->take is null && !$this->locking,
      'Grouped first rows require ordering and an unlocked query without a limit',
    );
    $fields = vec[];
    foreach (static::FIELDS as $name)
      $fields[] = Sql::identifier($name);
    $projection = Sql::join($fields, Sql::raw(', '));
    $partition = Sql::identifier($this->column($key)->name());
    $rank = '__lara_relation_rank';
    while (C\contains(static::FIELDS, $rank))
      $rank .= '_';
    $rankField = Sql::identifier($rank);
    $inner = Sql::raw('SELECT ')->then($projection)
      ->then(Sql::raw(', ROW_NUMBER() OVER (PARTITION BY '))
      ->then($partition)
      ->then(Sql::raw(' ORDER BY '))
      ->then($this->orderSql())
      ->then(Sql::raw(') AS '))
      ->then($rankField)
      ->then($this->fromWhere());
    $outer = Sql::raw('SELECT ')->then($projection)
      ->then(Sql::raw(' FROM '))
      ->then($inner->parens())
      ->then(Sql::raw(' AS ranked_relations WHERE '))
      ->then($rankField)
      ->then(Sql::raw(' = 1'));
    $rows = await ReadWriteConnection::read($this->db, $outer);
    return \HH\Lib\Vec\map($rows['rows'], $row ==> $this->hydrate($row));
  }

  public async function paginate(
    int $page,
    int $perPage,
  ): Awaitable<Page<TRow>> {
    $offset = Pagination::offset($page, $perPage);
    $total = await $this->count();
    $rows = await $this->limit($perPage, $offset)->get();
    return shape(
      'data' => $rows,
      'page' => $page,
      'per_page' => $perPage,
      'total' => $total,
      'last_page' => $total === 0 ? 1 : Math\int_div($total - 1, $perPage) + 1,
    );
  }

  public async function simplePaginate(
    int $page,
    int $perPage,
  ): Awaitable<shape('data' => vec<TRow>, 'has_more' => bool)> {
    invariant($perPage < \PHP_INT_MAX, 'Page size too large');
    $rows = await $this
      ->limit($perPage + 1, Pagination::offset($page, $perPage))
      ->get();
    return shape(
      'data' => \HH\Lib\Vec\take($rows, $perPage),
      'has_more' => C\count($rows) > $perPage,
    );
  }

  // Finish the order with a unique column so equal sort values page consistently.
  public async function cursorPaginate(
    int $size,
    ?string $cursor = null,
  ): Awaitable<CursorPage<TRow>> {
    invariant(
      $size > 0 &&
        $size < \PHP_INT_MAX &&
        !C\is_empty($this->orders) &&
        C\is_empty($this->orderExpressions),
      'Cursor pagination requires column ordering and a positive size',
    );
    $page = $this->limit($size + 1);
    $previous = false;
    if ($cursor is nonnull) {
      list($previous, $values) = Pagination::decode($cursor, $this->orders);
      $alternatives = vec[];
      $equal = vec[];
      foreach ($this->orders as $column => $direction) {
        $ascending = ($direction === Direction::ASC) !== $previous;
        $value = $values[C\count($equal)];
        $clause = $equal;
        $clause[] = Sql::compare(
          $column,
          $ascending ? Comparison::GT : Comparison::LT,
          $value,
        );
        $alternatives[] = Sql::allOf($clause);
        $equal[] = Sql::compare($column, Comparison::EQ, $value);
        $page->orders[$column] = $ascending ? Direction::ASC : Direction::DESC;
      }
      $page = $page->condition(Sql::anyOf($alternatives));
    }
    $rows = await $page->selectFields(static::FIELDS);
    $more = C\count($rows) > $size;
    $rows = \HH\Lib\Vec\take($rows, $size);
    if ($previous) $rows = \HH\Lib\Vec\reverse($rows);
    $first = C\first($rows);
    $last = C\last($rows);
    return shape(
      'data' => \HH\Lib\Vec\map($rows, $row ==> $this->hydrate($row)),
      'previous_cursor' =>
        $first is nonnull && ($previous ? $more : $cursor is nonnull)
          ? Pagination::token($first, $this->orders, true)
          : null,
      'next_cursor' =>
        $last is nonnull && ($previous ? $cursor is nonnull : $more)
          ? Pagination::token($last, $this->orders, false)
          : null,
    );
  }

  public async function count(): Awaitable<int> {
    $r = await ReadWriteConnection::read(
      $this->db,
      Sql::raw('SELECT COUNT(*) AS n')->then($this->fromWhere()),
    );
    return Value::integer($r['rows'][0]['n'] ?? null);
  }

  public async function countDistinct<T as Scalar>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<int> {
    $field = Sql::identifier($this->column($key)->name());
    $value = await $this->aggregate(
      Sql::raw('COUNT(DISTINCT ')->then($field)->then(Sql::raw(')')),
    );
    return Value::integer($value);
  }

  public async function exists(): Awaitable<bool> {
    if ($this->take === 0) return false;
    $result = await ReadWriteConnection::read(
      $this->db,
      $this->limit(1, $this->skip ?? 0)->select(Sql::raw('1')),
    );
    return !C\is_empty($result['rows']);
  }

  public async function sum<T as ?num>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<num> {
    $value =
      await $this->aggregate($this->aggregateField($key, Sql::raw('SUM')));
    return $value is null ? 0 : Value::number($value);
  }

  public async function average<T as ?num>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<?float> {
    $value =
      await $this->aggregate($this->aggregateField($key, Sql::raw('AVG')));
    return $value is null ? null : Value::decimalFloat($value);
  }

  public function min<T as Scalar>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<?T> {
    return $this->extreme($key, Sql::raw('MIN'));
  }

  public function max<T as Scalar>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<?T> {
    return $this->extreme($key, Sql::raw('MAX'));
  }

  private async function extreme<T as Scalar>(
    Label<TFields, Column<T>> $key,
    Sql $function,
  ): Awaitable<?T> {
    $value = await $this->aggregate($this->aggregateField($key, $function));
    if ($value is null) return null;
    $column = $this->column($key);
    return $column->read(dict[$column->name() => $value]);
  }

  private function aggregateField<T>(
    Label<TFields, Column<T>> $key,
    Sql $function,
  ): Sql {
    return
      $function->then(Sql::identifier($this->column($key)->name())->parens());
  }

  private async function aggregate(Sql $expression): Awaitable<mixed> {
    $result = await ReadWriteConnection::read(
      $this->db,
      Sql::raw('SELECT ')->then($expression)
        ->then(Sql::raw(' AS stat_value'))
        ->then($this->fromWhere()),
    );
    return $result['rows'][0]['stat_value'] ?? null;
  }

  public static function emptyStats(): NumericStats {
    return shape(
      'count' => 0,
      'count_values' => 0,
      'sum' => 0,
      'average' => null,
      'min' => null,
      'max' => null,
    );
  }

  public async function numericStats<TGroup as ?arraykey, T as ?num>(
    Label<TFields, Column<TGroup>> $groupKey,
    Label<TFields, Column<T>> $valueKey,
  ): Awaitable<dict<arraykey, NumericStats>> {
    $group = $this->column($groupKey);
    $groupField = Sql::identifier($group->name());
    $valueField = Sql::identifier($this->column($valueKey)->name())->parens();
    $projection = Sql::join(
      vec[
        $groupField->then(Sql::raw(' AS lara_group')),
        Sql::raw('COUNT(*) AS lara_count'),
        Sql::raw('COUNT')->then($valueField)
          ->then(Sql::raw(' AS lara_count_values')),
        Sql::raw('SUM')->then($valueField)->then(Sql::raw(' AS lara_sum')),
        Sql::raw('AVG')->then($valueField)->then(Sql::raw(' AS lara_avg')),
        Sql::raw('MIN')->then($valueField)->then(Sql::raw(' AS lara_min')),
        Sql::raw('MAX')->then($valueField)->then(Sql::raw(' AS lara_max')),
      ],
      Sql::raw(', '),
    );
    $sql = Sql::raw('SELECT ')->then($projection)
      ->then($this->fromWhere())
      ->then(Sql::raw(' GROUP BY '))
      ->then($groupField);
    $result = await ReadWriteConnection::read($this->db, $sql);
    $stats = dict[];
    foreach ($result['rows'] as $row) {
      $key = $group->read(dict[$group->name() => $row['lara_group'] ?? null]);
      if ($key is null) continue;
      $average = $row['lara_avg'] ?? null;
      $minimum = $row['lara_min'] ?? null;
      $maximum = $row['lara_max'] ?? null;
      $stats[$key] = shape(
        'count' => Value::integer($row['lara_count'] ?? null),
        'count_values' => Value::integer($row['lara_count_values'] ?? null),
        'sum' => Value::number($row['lara_sum'] ?? 0),
        'average' => $average is null ? null : Value::decimalFloat($average),
        'min' => $minimum is null ? null : Value::number($minimum),
        'max' => $maximum is null ? null : Value::number($maximum),
      );
    }
    return $stats;
  }

  public async function pluck<T>(
    Label<TFields, Column<T>> $key,
  ): Awaitable<vec<T>> {
    $column = $this->column($key);
    $result = await ReadWriteConnection::read(
      $this->db,
      $this->select(Sql::identifier($column->name())),
    );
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
