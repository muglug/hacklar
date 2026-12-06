namespace Hacklar;

use namespace HH\Lib\C;
abstract final class Writes {
    public static function fields(
        dict<arraykey, mixed> $shape,
        vec<string> $allowed,
    ): dict<string, \Hacklar\Scalar> {
        $values = dict[];
        foreach ($allowed as $field) {
            if (C\contains_key($shape, $field))
                $values[$field] = \Hacklar\Value::scalar($shape[$field]);
        }
        invariant(
            C\count($values) === C\count($shape),
            'Unexpected field in model write',
        );
        return $values;
    }

    public static function assignments(
        dict<string, \Hacklar\Scalar> $values,
    ): \Hacklar\Sql {
        invariant(!C\is_empty($values), 'An update needs at least one field');
        $parts = vec[];
        foreach ($values as $name => $value) {
            $parts[] = \Hacklar\Sql::identifier($name)
                ->then(\Hacklar\Sql::raw(' = '))
                ->then(\Hacklar\Sql::value($value));
        }
        return \Hacklar\Sql::join($parts, \Hacklar\Sql::raw(', '));
    }

    public static function insert(
        \Hacklar\Executor $db,
        string $table,
        vec<dict<string, \Hacklar\Scalar>> $rows,
        ?dict<string, \Hacklar\Scalar> $onConflict = null,
    ): Awaitable<int> {
        return self::insertRows($db, $table, $rows, $onConflict, null);
    }

    public static function upsertWithIncoming(
        \Hacklar\Executor $db,
        string $table,
        dict<string, \Hacklar\Scalar> $row,
        dict<string, \Hacklar\Scalar> $changes,
        string $incomingColumn,
    ): Awaitable<int> {
        return
            self::insertRows($db, $table, vec[$row], $changes, $incomingColumn);
    }

    private static async function insertRows(
        \Hacklar\Executor $db,
        string $table,
        vec<dict<string, \Hacklar\Scalar>> $rows,
        ?dict<string, \Hacklar\Scalar> $onConflict,
        ?string $incomingColumn,
    ): Awaitable<int> {
        if (C\is_empty($rows)) return 0;
        $first = $rows[0];
        $columns = vec[];
        foreach ($first as $name => $_)
            $columns[] = \Hacklar\Sql::identifier($name);
        $sql = \Hacklar\Sql::raw('INSERT INTO ')->then(
            \Hacklar\Sql::identifier($table),
        );
        if (C\is_empty($columns)) {
            invariant(
                C\count($rows) === 1,
                'Default-only inserts require one row',
            );
            $sql = $sql->then(
                $db->dialect() === \Hacklar\Dialect::SQLITE
                    ? \Hacklar\Sql::raw(' DEFAULT VALUES')
                    : \Hacklar\Sql::raw(' () VALUES ()'),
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
                    $tuple[] = \Hacklar\Sql::value($row[$name]);
                }
                $groups[] = \Hacklar\Sql::join($tuple, \Hacklar\Sql::raw(', '))
                    ->parens();
            }
            $sql = $sql->then(\Hacklar\Sql::raw(' '))
                ->then(
                    \Hacklar\Sql::join($columns, \Hacklar\Sql::raw(', '))
                        ->parens(),
                )
                ->then(\Hacklar\Sql::raw(' VALUES '))
                ->then(\Hacklar\Sql::join($groups, \Hacklar\Sql::raw(', ')));
        }
        if ($onConflict is nonnull) {
            $sql = $sql->then(
                $db->dialect() === \Hacklar\Dialect::SQLITE
                    ? \Hacklar\Sql::raw(' ON CONFLICT DO UPDATE SET ')
                    : \Hacklar\Sql::raw(' ON DUPLICATE KEY UPDATE '),
            )
                ->then(self::conflictAssignments(
                    $db->dialect(),
                    $onConflict,
                    $incomingColumn,
                ));
        }
        $result = await $db->execute($sql);
        return $result['affected'];
    }

    private static function conflictAssignments(
        \Hacklar\Dialect $dialect,
        dict<string, \Hacklar\Scalar> $changes,
        ?string $incomingColumn,
    ): \Hacklar\Sql {
        if ($incomingColumn is null) return self::assignments($changes);
        $column = \Hacklar\Sql::identifier($incomingColumn);
        $value = $dialect === \Hacklar\Dialect::SQLITE
            ? \Hacklar\Sql::raw('excluded.')->then($column)
            : \Hacklar\Sql::raw('VALUES')->then($column->parens());
        $incoming = $column->then(\Hacklar\Sql::raw(' = '))->then($value);
        return C\is_empty($changes)
            ? $incoming
            : self::assignments($changes)->then(\Hacklar\Sql::raw(', '))
                ->then($incoming);
    }
}
