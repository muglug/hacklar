namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Math, Str, Vec};

use type HH\EnumClass\Label;
abstract class Builder<TFields, TModel> {
  abstract const string TABLE;
  abstract const vec<string> FIELDS;
  abstract const vec<string> PRIMARY_KEY;
  abstract protected function column<T>(
    Label<TFields, \Lara\Column<T>> $key,
  ): \Lara\Column<T>;
  abstract protected function newModelFromBuilder(
    \Lara\RawRow $row,
  ): Awaitable<TModel>;
  abstract public function getModel(): TModel;

  private vec<\Lara\Sql> $clauses = vec[];
  private dict<string, \Lara\Direction> $orders = dict[];
  private dict<string, \Lara\Sql> $orderExpressions = dict[];
  private ?int $take = null;
  private ?int $skip = null;
  private bool $locking = false;

  private bool $useWritePdo = false;

  public function __construct(protected \Lara\Executor $db) {}

  public function useWritePdo(): this {
    $this->useWritePdo = true;
    return $this;
  }

  private function read(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
    return \Lara\ReadWriteConnection::read($this->db, $sql, $this->useWritePdo);
  }

  private function condition(\Lara\Sql $clause): this {
    $next = $this;
    $next->clauses[] = $clause;
    return $next;
  }

  public function where<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
    T $value,
    \Lara\Comparison $operator = \Lara\Comparison::EQ,
  ): this {
    return $this->condition(
      \Lara\Sql::compare($this->column($key)->name(), $operator, $value),
    );
  }

  public function whereRaw(\Lara\Sql $sql): this {
    return $this->condition($sql);
  }

  public function whereBetween<T as ?num>(
    Label<TFields, \Lara\Column<T>> $key,
    T $low,
    T $high,
  ): this {
    invariant($low is nonnull && $high is nonnull, 'BETWEEN needs two bounds');
    return $this->condition(
      \Lara\Sql::between($this->column($key)->name(), $low, $high),
    );
  }

  public function whereLike<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    string $pattern,
  ): this {
    return
      $this->condition(\Lara\Sql::like($this->column($key)->name(), $pattern));
  }

  private function document<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
  ): \Lara\Sql {
    return \Illuminate\Database\Query\Builder::column(
      static::TABLE,
      $this->column($key)->name(),
    );
  }

  public function whereJsonEq<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<arraykey> $path,
    \Lara\JsonScalar $expected,
  ): this {
    return $this->condition(\Lara\JsonQuery::eq(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $expected,
    ));
  }

  public function whereJsonIn<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<arraykey> $path,
    vec<\Lara\JsonScalar> $values,
  ): this {
    $document = $this->document($key);
    $dialect = $this->db->dialect();
    return $this->condition(\Lara\Sql::anyOf(
      \HH\Lib\Vec\map(
        $values,
        $value ==> \Lara\JsonQuery::eq($dialect, $document, $path, $value),
      ),
    ));
  }

  public function whereJsonHasKey<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<arraykey> $path,
    bool $present = true,
  ): this {
    return $this->condition(\Lara\JsonQuery::hasKey(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $present,
    ));
  }

  public function whereJsonContains<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<arraykey> $path,
    vec<\Lara\JsonScalar> $values,
    bool $present = true,
  ): this {
    return $this->condition(\Lara\JsonQuery::contains(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $values,
      $present,
    ));
  }

  public function whereJsonLength<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<arraykey> $path,
    \Lara\Comparison $comparison,
    int $length,
  ): this {
    return $this->condition(\Lara\JsonQuery::length(
      $this->db->dialect(),
      $this->document($key),
      $path,
      $comparison,
      $length,
    ));
  }

  public async function pluckJson<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<arraykey> $path,
  ): Awaitable<vec<mixed>> {
    $projection = \Lara\JsonQuery::projection(
      $this->db->dialect(),
      $this->document($key),
      $path,
    )
      ->then(\Lara\Sql::raw(' AS lara_json_value'));
    $result = await $this->read($this->select($projection));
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
        $matches[] = \Lara\Sql::like($column, '%'.$escaped.'%')
          ->then(\Lara\Sql::raw(' ESCAPE '))
          ->then(\Lara\Sql::value('!'));
      }
      $query = $query->condition(\Lara\Sql::anyOf($matches));
    }
    return $query;
  }

  public function whereIn<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<T> $values,
  ): this {
    return
      $this->condition(\Lara\Sql::inList($this->column($key)->name(), $values));
  }

  public function whereInQuery<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
    \Illuminate\Database\Query\Builder $query,
  ): this {
    return $this->whereInSubquery($key, $query->toSql());
  }

  protected function whereInSubquery<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
    \Lara\Sql $query,
  ): this {
    return $this->condition(
      \Lara\Sql::identifier($this->column($key)->name())
        ->then(\Lara\Sql::raw(' IN '))
        ->then($query->parens()),
    );
  }

  public function relatedKeys<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
  ): \Lara\Sql {
    invariant(!$this->locking, 'A related-model predicate cannot lock rows');
    $selected =
      $this->select(\Lara\Sql::identifier($this->column($key)->name()));
    // MySQL requires a derived table if a subquery used by IN has a LIMIT.
    return $this->take is null
      ? $selected
      : \Lara\Sql::raw('SELECT * FROM ')->then($selected->parens())
        ->then(\Lara\Sql::raw(' AS related_keys'));
  }

  public function anyOf((function(this): this) $group): this {
    return $this->condition(\Lara\Sql::anyOf($this->grouped($group)));
  }

  protected function allOf((function(this): this) $group): this {
    return $this->condition(\Lara\Sql::allOf($this->grouped($group)));
  }

  protected function negate((function(this): this) $group): this {
    return $this->condition(
      \Lara\Sql::raw('NOT COALESCE(')
        ->then(\Lara\Sql::allOf($this->grouped($group)))
        ->then(\Lara\Sql::raw(', 0)')),
    );
  }

  private function grouped((function(this): this) $group): vec<\Lara\Sql> {
    $empty = clone $this;
    $empty->clauses = vec[];
    return $group($empty)->clauses;
  }

  public function orderBy<T>(
    Label<TFields, \Lara\Column<T>> $key,
    \Lara\Direction $direction = \Lara\Direction::ASC,
  ): this {
    $next = $this;
    $name = $this->column($key)->name();
    $next->orders[$name] = $direction;
    return $next;
  }

  public function orderByJson<T as ?string>(
    Label<TFields, \Lara\Column<T>> $key,
    vec<arraykey> $path,
    \Lara\Direction $direction = \Lara\Direction::ASC,
  ): this {
    $next = $this;
    $name = $this->column($key)->name().'->'.(\json_encode($path) as string);
    $next->orders[$name] = $direction;
    $next->orderExpressions[$name] =
      \Lara\JsonQuery::scalar($this->document($key), $path);
    return $next;
  }

  protected function pageBy<T as arraykey>(
    Label<TFields, \Lara\Column<T>> $key,
    ?T $cursor,
    int $size,
  ): this {
    invariant($size > 0, 'Page size must be positive');
    $page = clone $this;
    $page->orders = dict[];
    $page->orderExpressions = dict[];
    $page = $page->orderBy($key)->limit($size);
    return $cursor is null
      ? $page
      : $page->where($key, $cursor, \Lara\Comparison::GT);
  }

  public function limit(int $limit, int $offset = 0): this {
    invariant($limit >= 0 && $offset >= 0, 'Negative limit or offset');
    $next = $this;
    $next->take = $limit;
    $next->skip = $offset;
    return $next;
  }

  public function lockForUpdate(): this {
    invariant(
      $this->db is \Lara\Transaction &&
        $this->db->dialect() === \Lara\Dialect::MYSQL,
      'FOR UPDATE requires a MySQL transaction',
    );
    $next = $this;
    $next->locking = $this->db->dialect() === \Lara\Dialect::MYSQL;
    return $next;
  }

  private function predicate(): \Lara\Sql {
    return \Lara\Sql::allOf($this->clauses);
  }

  private function fromWhere(): \Lara\Sql {
    return \Lara\Sql::raw(' FROM ')->then(\Lara\Sql::identifier(static::TABLE))
      ->then(\Lara\Sql::raw(' WHERE '))
      ->then($this->predicate());
  }

  private function select(\Lara\Sql $columns): \Lara\Sql {
    $sql = \Lara\Sql::raw('SELECT ')->then($columns)->then($this->fromWhere());
    if (!C\is_empty($this->orders)) {
      $sql = $sql->then(\Lara\Sql::raw(' ORDER BY '))
        ->then($this->orderSql());
    }
    if ($this->take is nonnull)
      $sql = $sql->then(\Lara\Sql::raw(' LIMIT '))
        ->then(\Lara\Sql::value($this->take));
    if ($this->skip is nonnull && $this->skip > 0)
      $sql = $sql->then(\Lara\Sql::raw(' OFFSET '))
        ->then(\Lara\Sql::value($this->skip));
    if ($this->locking) $sql = $sql->then(\Lara\Sql::raw(' FOR UPDATE'));
    return $sql;
  }

  private function orderSql(): \Lara\Sql {
    $orders = vec[];
    foreach ($this->orders as $column => $direction)
      $orders[] = (
        $this->orderExpressions[$column] ?? \Lara\Sql::identifier($column)
      )->then(
        $direction === \Lara\Direction::ASC
          ? \Lara\Sql::raw(' ASC')
          : \Lara\Sql::raw(' DESC'),
      );
    return \Lara\Sql::join($orders, \Lara\Sql::raw(', '));
  }

  protected async function selectFields(
    vec<string> $names,
  ): Awaitable<vec<\Lara\RawRow>> {
    $fields = vec[];
    foreach ($names as $name)
      $fields[] = \Lara\Sql::identifier($name);
    $result = await $this->read(
      $this->select(\Lara\Sql::join($fields, \Lara\Sql::raw(', '))),
    );
    return $result['rows'];
  }

  public function toSql(): \Lara\Sql {
    $fields = vec[];
    foreach (static::FIELDS as $name)
      $fields[] = \Lara\Sql::identifier($name);
    return $this->select(\Lara\Sql::join($fields, \Lara\Sql::raw(', ')));
  }

  public async function hydrate(
    vec<\Lara\RawRow> $items,
  ): Awaitable<vec<TModel>> {
    $models = vec[];
    foreach ($items as $item)
      $models[] = await $this->newModelFromBuilder($item);
    return $models;
  }

  public async function getModels(): Awaitable<vec<TModel>> {
    $result = await $this->read($this->toSql());
    return await $this->hydrate($result['rows']);
  }

  public function get(): Awaitable<vec<TModel>> {
    return $this->getModels();
  }

  public async function first(): Awaitable<?TModel> {
    $models = await $this->limit(1, $this->skip ?? 0)->get();
    return $models[0] ?? null;
  }

  public async function firstPerGroup<T>(
    Label<TFields, \Lara\Column<T>> $key,
  ): Awaitable<vec<TModel>> {
    invariant(
      !C\is_empty($this->orders) && $this->take is null && !$this->locking,
      'Grouped first rows require ordering and an unlocked query without a limit',
    );
    $fields = vec[];
    foreach (static::FIELDS as $name)
      $fields[] = \Lara\Sql::identifier($name);
    $projection = \Lara\Sql::join($fields, \Lara\Sql::raw(', '));
    $partition = \Lara\Sql::identifier($this->column($key)->name());
    $rank = '__lara_relation_rank';
    while (C\contains(static::FIELDS, $rank))
      $rank .= '_';
    $rankField = \Lara\Sql::identifier($rank);
    $inner = \Lara\Sql::raw('SELECT ')->then($projection)
      ->then(\Lara\Sql::raw(', ROW_NUMBER() OVER (PARTITION BY '))
      ->then($partition)
      ->then(\Lara\Sql::raw(' ORDER BY '))
      ->then($this->orderSql())
      ->then(\Lara\Sql::raw(') AS '))
      ->then($rankField)
      ->then($this->fromWhere());
    $outer = \Lara\Sql::raw('SELECT ')->then($projection)
      ->then(\Lara\Sql::raw(' FROM '))
      ->then($inner->parens())
      ->then(\Lara\Sql::raw(' AS ranked_relations WHERE '))
      ->then($rankField)
      ->then(\Lara\Sql::raw(' = 1'));
    $rows = await $this->read($outer);
    return await $this->hydrate($rows['rows']);
  }

  public async function paginate(
    int $page,
    int $perPage,
  ): Awaitable<\Lara\Page<TModel>> {
    $offset = \Lara\Pagination::offset($page, $perPage);
    $total = await $this->count();
    $models = vec[];
    if ($total !== 0) $models = await $this->limit($perPage, $offset)->get();
    return shape(
      'data' => $models,
      'page' => $page,
      'per_page' => $perPage,
      'total' => $total,
      'last_page' => $total === 0 ? 1 : Math\int_div($total - 1, $perPage) + 1,
    );
  }

  public async function simplePaginate(
    int $page,
    int $perPage,
  ): Awaitable<shape('data' => vec<TModel>, 'has_more' => bool)> {
    invariant($perPage < \PHP_INT_MAX, 'Page size too large');
    $rows = await $this
      ->limit($perPage + 1, \Lara\Pagination::offset($page, $perPage))
      ->get();
    return shape(
      'data' => Vec\take($rows, $perPage),
      'has_more' => C\count($rows) > $perPage,
    );
  }

  // Finish the order with a unique column so equal sort values page consistently.
  public async function cursorPaginate(
    int $size,
    ?string $cursor = null,
  ): Awaitable<\Lara\CursorPage<TModel>> {
    if (C\is_empty($this->orders)) {
      foreach (static::PRIMARY_KEY as $key)
        $this->orders[$key] = \Lara\Direction::ASC;
    }
    invariant(
      $size > 0 &&
        $size < \PHP_INT_MAX &&
        !C\is_empty($this->orders) &&
        C\is_empty($this->orderExpressions),
      'Cursor pagination requires column ordering and a positive size',
    );
    $page = (clone $this)->limit($size + 1);
    $previous = false;
    if ($cursor is nonnull) {
      list($previous, $values) =
        \Lara\Pagination::decode($cursor, $this->orders);
      $alternatives = vec[];
      $equal = vec[];
      foreach ($this->orders as $column => $direction) {
        $ascending = ($direction === \Lara\Direction::ASC) !== $previous;
        $value = $values[C\count($equal)];
        $clause = $equal;
        $clause[] = \Lara\Sql::compare(
          $column,
          $ascending ? \Lara\Comparison::GT : \Lara\Comparison::LT,
          $value,
        );
        $alternatives[] = \Lara\Sql::allOf($clause);
        $equal[] = \Lara\Sql::compare($column, \Lara\Comparison::EQ, $value);
        $page->orders[$column] =
          $ascending ? \Lara\Direction::ASC : \Lara\Direction::DESC;
      }
      $page = $page->condition(\Lara\Sql::anyOf($alternatives));
    }
    $rows = await $page->selectFields(static::FIELDS);
    $more = C\count($rows) > $size;
    $rows = Vec\take($rows, $size);
    if ($previous) $rows = Vec\reverse($rows);
    $first = C\first($rows);
    $last = C\last($rows);
    return shape(
      'data' => await $this->hydrate($rows),
      'previous_cursor' =>
        $first is nonnull && ($previous ? $more : $cursor is nonnull)
          ? \Lara\Pagination::token($first, $this->orders, true)
          : null,
      'next_cursor' =>
        $last is nonnull && ($previous ? $cursor is nonnull : $more)
          ? \Lara\Pagination::token($last, $this->orders, false)
          : null,
    );
  }

  public async function count(): Awaitable<int> {
    $r = await $this->read(
      \Lara\Sql::raw('SELECT COUNT(*) AS n')->then($this->fromWhere()),
    );
    return \Lara\Value::integer($r['rows'][0]['n'] ?? null);
  }

  public async function countDistinct<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
  ): Awaitable<int> {
    $field = \Lara\Sql::identifier($this->column($key)->name());
    $value = await $this->aggregate(
      \Lara\Sql::raw('COUNT(DISTINCT ')->then($field)
        ->then(\Lara\Sql::raw(')')),
    );
    return \Lara\Value::integer($value);
  }

  public async function exists(): Awaitable<bool> {
    if ($this->take === 0) return false;
    $result = await $this->read(
      $this->limit(1, $this->skip ?? 0)->select(\Lara\Sql::raw('1')),
    );
    return !C\is_empty($result['rows']);
  }

  public async function sum<T as ?num>(
    Label<TFields, \Lara\Column<T>> $key,
  ): Awaitable<num> {
    $value = await $this->aggregate(
      $this->aggregateField($key, \Lara\Sql::raw('SUM')),
    );
    return $value is null ? 0 : \Lara\Value::number($value);
  }

  public async function average<T as ?num>(
    Label<TFields, \Lara\Column<T>> $key,
  ): Awaitable<?float> {
    $value = await $this->aggregate(
      $this->aggregateField($key, \Lara\Sql::raw('AVG')),
    );
    return $value is null ? null : \Lara\Value::decimalFloat($value);
  }

  public function min<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
  ): Awaitable<?T> {
    return $this->extreme($key, \Lara\Sql::raw('MIN'));
  }

  public function max<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
  ): Awaitable<?T> {
    return $this->extreme($key, \Lara\Sql::raw('MAX'));
  }

  private async function extreme<T as \Lara\Scalar>(
    Label<TFields, \Lara\Column<T>> $key,
    \Lara\Sql $function,
  ): Awaitable<?T> {
    $value = await $this->aggregate($this->aggregateField($key, $function));
    if ($value is null) return null;
    $column = $this->column($key);
    return $column->read(dict[$column->name() => $value]);
  }

  private function aggregateField<T>(
    Label<TFields, \Lara\Column<T>> $key,
    \Lara\Sql $function,
  ): \Lara\Sql {
    return $function->then(
      \Lara\Sql::identifier($this->column($key)->name())->parens(),
    );
  }

  private async function aggregate(\Lara\Sql $expression): Awaitable<mixed> {
    $result = await $this->read(
      \Lara\Sql::raw('SELECT ')->then($expression)
        ->then(\Lara\Sql::raw(' AS stat_value'))
        ->then($this->fromWhere()),
    );
    return $result['rows'][0]['stat_value'] ?? null;
  }

  public static function emptyStats(): \Lara\NumericStats {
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
    Label<TFields, \Lara\Column<TGroup>> $groupKey,
    Label<TFields, \Lara\Column<T>> $valueKey,
  ): Awaitable<dict<arraykey, \Lara\NumericStats>> {
    $group = $this->column($groupKey);
    $groupField = \Lara\Sql::identifier($group->name());
    $valueField =
      \Lara\Sql::identifier($this->column($valueKey)->name())->parens();
    $projection = \Lara\Sql::join(
      vec[
        $groupField->then(\Lara\Sql::raw(' AS lara_group')),
        \Lara\Sql::raw('COUNT(*) AS lara_count'),
        \Lara\Sql::raw('COUNT')->then($valueField)
          ->then(\Lara\Sql::raw(' AS lara_count_values')),
        \Lara\Sql::raw('SUM')->then($valueField)
          ->then(\Lara\Sql::raw(' AS lara_sum')),
        \Lara\Sql::raw('AVG')->then($valueField)
          ->then(\Lara\Sql::raw(' AS lara_avg')),
        \Lara\Sql::raw('MIN')->then($valueField)
          ->then(\Lara\Sql::raw(' AS lara_min')),
        \Lara\Sql::raw('MAX')->then($valueField)
          ->then(\Lara\Sql::raw(' AS lara_max')),
      ],
      \Lara\Sql::raw(', '),
    );
    $sql = \Lara\Sql::raw('SELECT ')->then($projection)
      ->then($this->fromWhere())
      ->then(\Lara\Sql::raw(' GROUP BY '))
      ->then($groupField);
    $result = await $this->read($sql);
    $stats = dict[];
    foreach ($result['rows'] as $row) {
      $key = $group->read(dict[$group->name() => $row['lara_group'] ?? null]);
      if ($key is null) continue;
      $average = $row['lara_avg'] ?? null;
      $minimum = $row['lara_min'] ?? null;
      $maximum = $row['lara_max'] ?? null;
      $stats[$key] = shape(
        'count' => \Lara\Value::integer($row['lara_count'] ?? null),
        'count_values' =>
          \Lara\Value::integer($row['lara_count_values'] ?? null),
        'sum' => \Lara\Value::number($row['lara_sum'] ?? 0),
        'average' =>
          $average is null ? null : \Lara\Value::decimalFloat($average),
        'min' => $minimum is null ? null : \Lara\Value::number($minimum),
        'max' => $maximum is null ? null : \Lara\Value::number($maximum),
      );
    }
    return $stats;
  }

  public async function pluck<T>(
    Label<TFields, \Lara\Column<T>> $key,
  ): Awaitable<vec<T>> {
    $column = $this->column($key);
    $result =
      await $this->read($this->select(\Lara\Sql::identifier($column->name())));
    $values = vec[];
    foreach ($result['rows'] as $row)
      $values[] = $column->read($row);
    return $values;
  }

  private function writePredicate(): \Lara\Sql {
    if ($this->take is null && ($this->skip ?? 0) === 0)
      return $this->predicate();
    $keys = \HH\Lib\Vec\map(
      static::PRIMARY_KEY,
      $key ==> \Lara\Sql::identifier($key),
    );
    invariant(!C\is_empty($keys), 'A limited write requires a primary key');
    $columns = \Lara\Sql::join($keys, \Lara\Sql::raw(', '));
    $selected = $this->select($columns);
    return (C\count($keys) === 1 ? $columns : $columns->parens())
      ->then(\Lara\Sql::raw(' IN (SELECT * FROM '))
      ->then($selected->parens())
      ->then(\Lara\Sql::raw(' AS lara_write_rows)'));
  }

  protected async function updateFields(
    dict<string, \Lara\Scalar> $values,
  ): Awaitable<int> {
    $sql = \Lara\Sql::raw('UPDATE ')->then(\Lara\Sql::identifier(static::TABLE))
      ->then(\Lara\Sql::raw(' SET '))
      ->then(\Lara\Writes::assignments($values))
      ->then(\Lara\Sql::raw(' WHERE '))
      ->then($this->writePredicate());
    $r = await $this->db->execute($sql);
    return $r['affected'];
  }

  protected async function deleteRows(): Awaitable<int> {
    $r = await $this->db
      ->execute(\Lara\Sql::raw('DELETE')->then($this->fromWhere()));
    return $r['affected'];
  }
}
