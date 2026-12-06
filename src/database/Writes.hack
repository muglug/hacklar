namespace Lara;

use namespace HH\Lib\C;

abstract final class Writes {
  public static function fields(
    dict<arraykey, mixed> $shape,
    vec<string> $allowed,
  ): dict<string, Scalar> {
    $values = dict[];
    foreach ($allowed as $field) {
      if (C\contains_key($shape, $field))
        $values[$field] = Value::scalar($shape[$field]);
    }
    invariant(
      C\count($values) === C\count($shape),
      'Unexpected field in model write',
    );
    return $values;
  }

  public static function assignments(dict<string, Scalar> $values): Sql {
    invariant(!C\is_empty($values), 'An update needs at least one field');
    $parts = vec[];
    foreach ($values as $name => $value) {
      $parts[] =
        Sql::identifier($name)->then(Sql::raw(' = '))->then(Sql::value($value));
    }
    return Sql::join($parts, Sql::raw(', '));
  }

  public static async function insert(
    Executor $db,
    string $table,
    vec<dict<string, Scalar>> $rows,
    ?dict<string, Scalar> $onConflict = null,
  ): Awaitable<int> {
    if (C\is_empty($rows)) return 0;
    $first = $rows[0];
    $columns = vec[];
    foreach ($first as $name => $_)
      $columns[] = Sql::identifier($name);
    $sql = Sql::raw('INSERT INTO ')->then(Sql::identifier($table));
    if (C\is_empty($columns)) {
      invariant(C\count($rows) === 1, 'Default-only inserts require one row');
      $sql = $sql->then(
        $db->dialect() === Dialect::SQLITE
          ? Sql::raw(' DEFAULT VALUES')
          : Sql::raw(' () VALUES ()'),
      );
    } else {
      $groups = vec[];
      foreach ($rows as $row) {
        invariant(
          C\count($row) === C\count($first),
          'Bulk insert rows have different fields',
        );
        $tuple = vec[];
        foreach ($first as $name => $_) {
          invariant(
            C\contains_key($row, $name),
            'Bulk insert row is missing %s',
            (string)$name,
          );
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
