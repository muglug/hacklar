namespace Lara;

use namespace HH\Lib\C;
abstract final class Writes {
    public static function fields(
        dict<arraykey, mixed> $shape,
        vec<string> $allowed,
    ): dict<string, \Lara\Scalar> {
        $values = dict[];
        foreach ($allowed as $field) {
            if (C\contains_key($shape, $field))
                $values[$field] = \Lara\Value::scalar($shape[$field]);
        }
        invariant(
            C\count($values) === C\count($shape),
            'Unexpected field in model write',
        );
        return $values;
    }

    public static function assignments(
        dict<string, \Lara\Scalar> $values,
    ): \Lara\Sql {
        invariant(!C\is_empty($values), 'An update needs at least one field');
        $parts = vec[];
        foreach ($values as $name => $value) {
            $parts[] = \Lara\Sql::identifier($name)->then(\Lara\Sql::raw(' = '))
                ->then(\Lara\Sql::value($value));
        }
        return \Lara\Sql::join($parts, \Lara\Sql::raw(', '));
    }

    public static async function insert(
        \Lara\Executor $db,
        string $table,
        vec<dict<string, \Lara\Scalar>> $rows,
        ?dict<string, \Lara\Scalar> $onConflict = null,
    ): Awaitable<int> {
        if (C\is_empty($rows)) return 0;
        $first = $rows[0];
        $columns = vec[];
        foreach ($first as $name => $_)
            $columns[] = \Lara\Sql::identifier($name);
        $sql =
            \Lara\Sql::raw('INSERT INTO ')->then(\Lara\Sql::identifier($table));
        if (C\is_empty($columns)) {
            invariant(
                C\count($rows) === 1,
                'Default-only inserts require one row',
            );
            $sql = $sql->then(
                $db->dialect() === \Lara\Dialect::SQLITE
                    ? \Lara\Sql::raw(' DEFAULT VALUES')
                    : \Lara\Sql::raw(' () VALUES ()'),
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
                    $tuple[] = \Lara\Sql::value($row[$name]);
                }
                $groups[] =
                    \Lara\Sql::join($tuple, \Lara\Sql::raw(', '))->parens();
            }
            $sql = $sql->then(\Lara\Sql::raw(' '))
                ->then(
                    \Lara\Sql::join($columns, \Lara\Sql::raw(', '))->parens(),
                )
                ->then(\Lara\Sql::raw(' VALUES '))
                ->then(\Lara\Sql::join($groups, \Lara\Sql::raw(', ')));
        }
        if ($onConflict is nonnull) {
            $sql = $sql->then(
                $db->dialect() === \Lara\Dialect::SQLITE
                    ? \Lara\Sql::raw(' ON CONFLICT DO UPDATE SET ')
                    : \Lara\Sql::raw(' ON DUPLICATE KEY UPDATE '),
            )
                ->then(self::assignments($onConflict));
        }
        $result = await $db->execute($sql);
        return $result['affected'];
    }
}
