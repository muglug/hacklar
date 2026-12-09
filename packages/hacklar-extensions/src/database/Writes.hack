namespace Hacklar;

use namespace HH\Lib\{C, Dict, Vec};
use type HH\MemberOf;
use type Illuminate\Database\Eloquent\{Builder, Model};

type UpsertColumn<TFields> = MemberOf<TFields, NamedColumn>;

abstract final class Writes {
    public static function fields(
        dict<arraykey, mixed> $shape,
        vec<string> $allowed,
    ): dict<string, \HackCompat\Scalar> {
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
        dict<string, \HackCompat\Scalar> $values,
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
        vec<dict<string, \HackCompat\Scalar>> $rows,
        ?dict<string, \HackCompat\Scalar> $onConflict = null,
    ): Awaitable<int> {
        return self::insertRows($db, $table, $rows, $onConflict, null, vec[]);
    }

    public static function upsertWithIncoming(
        \Hacklar\Executor $db,
        string $table,
        dict<string, \HackCompat\Scalar> $row,
        dict<string, \HackCompat\Scalar> $changes,
        string $incomingColumn,
    ): Awaitable<int> {
        return self::insertRows(
            $db,
            $table,
            vec[$row],
            $changes,
            null,
            vec[$incomingColumn],
        );
    }

    public static async function upsert(
        \Hacklar\Executor $db,
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $rows,
        vec<string> $uniqueBy,
        vec<string> $update,
    ): Awaitable<int> {
        if (C\is_empty($rows)) return 0;
        if (C\is_empty($uniqueBy)) {
            throw new \InvalidArgumentException(
                'An upsert needs at least one conflict-target column',
            );
        }
        return await self::insertRows(
            $db,
            $table,
            $rows,
            C\is_empty($update) ? null : dict[],
            $uniqueBy,
            $update,
        );
    }

    public static function upsertBatch<
        TFields,
        TInsert,
        TUpdate,
        TModel,
        TRelations,
    >(
        Model<TFields, TInsert, TUpdate, TModel, TRelations> $model,
        class<Builder<TFields, TModel, TRelations>> $query,
        vec<dict<string, \HackCompat\Scalar>> $rows,
        vec<UpsertColumn<TFields>> $uniqueBy,
        ?vec<UpsertColumn<TFields>> $update,
        dict<arraykey, mixed> $supplied,
    ): Awaitable<int> {
        $target = Vec\map($uniqueBy, $column ==> $column->name());
        $columns = $update is null
            ? Vec\filter(
                $query::UPDATE_FIELDS,
                $name ==> C\contains_key($supplied, $name),
            )
            : Vec\map($update, $column ==> $column->name());
        foreach ($columns as $column) {
            if (!C\contains($query::UPDATE_FIELDS, $column)) {
                throw new \InvalidArgumentException(
                    'Cannot update column '.$column.' on conflict',
                );
            }
        }
        list($rows, $updated) = self::prepareUpsertRows($model, $query, $rows);
        if ($updated is nonnull) $columns[] = $updated;
        return self::upsert(
            $model->getConnection(),
            $query::TABLE,
            $rows,
            $target,
            Vec\unique($columns),
        );
    }

    public static function prepareUpsertRows<
        TFields,
        TInsert,
        TUpdate,
        TModel,
        TRelations,
    >(
        Model<TFields, TInsert, TUpdate, TModel, TRelations> $model,
        class<Builder<TFields, TModel, TRelations>> $query,
        vec<dict<string, \HackCompat\Scalar>> $rows,
    ): (vec<dict<string, \HackCompat\Scalar>>, ?string) {
        if (!$model->usesTimestamps()) return tuple($rows, null);
        $timestamp = $model->freshTimestampString();
        $updated = $model->getUpdatedAtColumn();
        $defaults = dict[];
        foreach (vec[$model->getCreatedAtColumn(), $updated] as $column) {
            if (
                $column is nonnull &&
                C\contains($query::FIELDS, $column) &&
                !C\contains_key($query::ENCRYPTED, $column)
            ) {
                $defaults[$column] = $timestamp;
            }
        }
        return tuple(
            Vec\map($rows, $row ==> Dict\merge($defaults, $row)),
            $updated is nonnull &&
            C\contains_key($defaults, $updated) &&
            C\contains($query::UPDATE_FIELDS, $updated)
                ? $updated
                : null,
        );
    }

    private static async function insertRows(
        \Hacklar\Executor $db,
        string $table,
        vec<dict<string, \HackCompat\Scalar>> $rows,
        ?dict<string, \HackCompat\Scalar> $onConflict,
        ?vec<string> $uniqueBy,
        vec<string> $incomingColumns,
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
            $dialect = $db->dialect();
            $sql = $sql->then(self::conflictClause($dialect, $uniqueBy))
                ->then(self::conflictAssignments(
                    $dialect,
                    $onConflict,
                    $incomingColumns,
                ));
        }
        $result = await $db->execute($sql);
        return $result['affected'];
    }

    private static function conflictClause(
        \Hacklar\Dialect $dialect,
        ?vec<string> $uniqueBy,
    ): \Hacklar\Sql {
        if ($dialect === \Hacklar\Dialect::MYSQL)
            return \Hacklar\Sql::raw(' ON DUPLICATE KEY UPDATE ');
        $clause = \Hacklar\Sql::raw(' ON CONFLICT');
        if ($uniqueBy is nonnull) {
            $columns = Vec\map($uniqueBy, \Hacklar\Sql::identifier<>);
            $clause = $clause->then(\Hacklar\Sql::raw(' '))
                ->then(
                    \Hacklar\Sql::join($columns, \Hacklar\Sql::raw(', '))
                        ->parens(),
                );
        }
        return $clause->then(\Hacklar\Sql::raw(' DO UPDATE SET '));
    }

    private static function conflictAssignments(
        \Hacklar\Dialect $dialect,
        dict<string, \HackCompat\Scalar> $changes,
        vec<string> $incomingColumns,
    ): \Hacklar\Sql {
        if (C\is_empty($incomingColumns)) return self::assignments($changes);
        $assignments =
            C\is_empty($changes) ? vec[] : vec[self::assignments($changes)];
        foreach ($incomingColumns as $name) {
            $column = \Hacklar\Sql::identifier($name);
            $value = $dialect === \Hacklar\Dialect::SQLITE
                ? \Hacklar\Sql::raw('excluded.')->then($column)
                : \Hacklar\Sql::raw('VALUES')->then($column->parens());
            $assignments[] =
                $column->then(\Hacklar\Sql::raw(' = '))->then($value);
        }
        return \Hacklar\Sql::join($assignments, \Hacklar\Sql::raw(', '));
    }
}
