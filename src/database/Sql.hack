namespace Lara;

use namespace HH\Lib\{C, Regex, SQL, Str};

// Keep the native query tree and the PDO placeholder list in step.
final class Sql {
  private function __construct(
    private string $text,
    private vec<Scalar> $bindings,
    private SQL\Query $mysql,
  ) {}

  public function text(): string {
    return $this->text;
  }
  public function bindings(): vec<Scalar> {
    return $this->bindings;
  }
  public function mysql(): SQL\Query {
    return $this->mysql;
  }

  public static function raw(SqlLiteral $literal): Sql {
    // The public format-string parameter already enforces a literal at the call site.
    /* HH_FIXME[4027] Forward the checked format to the native constructor. */
    $query = new SQL\Query($literal);
    return new Sql(Str\replace($literal, '%%', '%'), vec[], $query);
  }

  private static function quotedIdentifier(string $name): string {
    invariant(
      Regex\matches($name, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
      'Invalid SQL identifier %s',
      $name,
    );
    return '`'.$name.'`';
  }

  public static function identifier(string $name): Sql {
    return
      new Sql(self::quotedIdentifier($name), vec[], new SQL\Query('%C', $name));
  }

  private static function mysqlValue(Scalar $value): SQL\Query {
    if ($value is string) return new SQL\Query('%s', $value);
    if ($value is int) return new SQL\Query('%d', $value);
    if ($value is float && \is_finite($value))
      return new SQL\Query('%f', $value);
    if ($value is null) return new SQL\Query('NULL');
    throw new \InvalidArgumentException('Expected a scalar database value');
  }

  public static function value(Scalar $value): Sql {
    return new Sql('?', vec[$value], self::mysqlValue($value));
  }

  public static function compare(
    string $column,
    Comparison $op,
    Scalar $value,
  ): Sql {
    $field = self::quotedIdentifier($column);
    switch ($op) {
      case Comparison::EQ:
        if ($value is null)
          return new Sql(
            $field.' IS NULL',
            vec[],
            new SQL\Query('%C IS NULL', $column),
          );
        $query = $value is string
          ? new SQL\Query('%C = %s', $column, $value)
          : new SQL\Query('%C = %Q', $column, self::mysqlValue($value));
        break;
      case Comparison::NE:
        if ($value is null)
          return new Sql(
            $field.' IS NOT NULL',
            vec[],
            new SQL\Query('%C IS NOT NULL', $column),
          );
        $query = new SQL\Query('%C <> %Q', $column, self::mysqlValue($value));
        break;
      case Comparison::GT:
        $query = new SQL\Query('%C > %Q', $column, self::mysqlValue($value));
        break;
      case Comparison::LT:
        $query = new SQL\Query('%C < %Q', $column, self::mysqlValue($value));
        break;
    }
    return new Sql($field.' '.(string)$op.' ?', vec[$value], $query);
  }

  public static function like(string $column, string $pattern): Sql {
    return new Sql(
      self::quotedIdentifier($column).' LIKE ?',
      vec[$pattern],
      new SQL\Query('%C LIKE %s', $column, $pattern),
    );
  }

  public static function between(string $column, num $low, num $high): Sql {
    $lower = Value::scalar($low);
    $upper = Value::scalar($high);
    return new Sql(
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

  public static function inList(string $column, vec<Scalar> $values): Sql {
    $field = self::quotedIdentifier($column);
    if (C\is_empty($values)) {
      return new Sql(
        $field.' IN (NULL)',
        vec[],
        new SQL\Query('%C IN (NULL)', $column),
      );
    }
    $items = vec[];
    foreach ($values as $v)
      $items[] = self::value($v);
    $list = self::join($items, new Sql(', ', vec[], new SQL\Query(', ')));
    return new Sql(
      $field.' IN ('.$list->text.')',
      $list->bindings,
      new SQL\Query('%C IN (%Q)', $column, $list->mysql),
    );
  }

  public static function allOf(vec<Sql> $clauses): Sql {
    if (C\is_empty($clauses))
      return new Sql('1 = 1', vec[], new SQL\Query('1 = 1'));
    return
      self::join($clauses, new Sql(' AND ', vec[], new SQL\Query(' AND ')));
  }

  public static function anyOf(vec<Sql> $clauses): Sql {
    invariant(!C\is_empty($clauses), 'Expected at least one grouped predicate');
    return self::join($clauses, new Sql(' OR ', vec[], new SQL\Query(' OR ')))
      ->parens();
  }

  public function then(Sql $next): Sql {
    $values = $this->bindings;
    foreach ($next->bindings as $v)
      $values[] = $v;
    return new Sql(
      $this->text.$next->text,
      $values,
      new SQL\Query('%Q%Q', $this->mysql, $next->mysql),
    );
  }

  public function parens(): Sql {
    return new Sql(
      '('.$this->text.')',
      $this->bindings,
      new SQL\Query('(%Q)', $this->mysql),
    );
  }

  public static function join(vec<Sql> $parts, Sql $separator): Sql {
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
