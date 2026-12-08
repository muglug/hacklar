namespace HackCompat\Testing;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Connection;

/**
 * The table queries Laravel's database constraints run through the query
 * builder (where($data)->exists(), count() and the similar-row lookup).
 * The typed query builder takes model column labels, so these build the
 * SQL for a table and plain column names.
 */
final abstract class DatabaseRows {
    // Whether a row matches the attributes, with the extra conditions.
    public static async function exists(
        Connection $database,
        string $table,
        dict<string, \HackCompat\Scalar> $data,
        vec<\Hacklar\Sql> $extra = vec[],
    ): Awaitable<bool> {
        $result = await $database->execute(
            \Hacklar\Sql::raw('SELECT 1 AS present FROM ')
                ->then(\Hacklar\Sql::identifier($table))
                ->then(self::where($data, $extra))
                ->then(\Hacklar\Sql::raw(' LIMIT 1')),
        );
        return !C\is_empty($result['rows']);
    }

    // The number of rows matching the attributes.
    public static async function count(
        Connection $database,
        string $table,
        dict<string, \HackCompat\Scalar> $data = dict[],
    ): Awaitable<int> {
        $result = await $database->execute(
            \Hacklar\Sql::raw('SELECT COUNT(*) AS aggregate FROM ')
                ->then(\Hacklar\Sql::identifier($table))
                ->then(self::where($data, vec[])),
        );
        return (int)($result['rows'][0]['aggregate'] ?? 0);
    }

    // Laravel's "Found similar results" note for a failed match: rows that
    // share the first attribute, or else the first rows of the table.
    // Whether a matching row exists, and the additional failure
    // information when none does.
    public static async function find(
        Connection $database,
        string $table,
        dict<string, \HackCompat\Scalar> $data,
        vec<\Hacklar\Sql> $extra,
        int $show,
    ): Awaitable<(bool, string)> {
        $found = await self::exists($database, $table, $data, $extra);
        if ($found) return tuple(true, '');
        $info = await self::additionalInfo($database, $table, $data, $show);
        return tuple(false, $info);
    }

    public static async function additionalInfo(
        Connection $database,
        string $table,
        dict<string, \HackCompat\Scalar> $data,
        int $show = 3,
    ): Awaitable<string> {
        if (C\is_empty($data)) {
            $total = await self::count($database, $table);
            return $total === 0 ? 'The table is empty' : '';
        }
        $columns = Vec\keys($data);
        $first = C\first_keyx($data);
        $similar = dict[$first => $data[$first]];
        $rows =
            await self::select($database, $table, $columns, $similar, $show);
        $filter = $similar;
        if (!C\is_empty($rows)) {
            $description = 'Found similar results: '.self::encode($rows);
        } else {
            $filter = dict[];
            $rows =
                await self::select($database, $table, $columns, $filter, $show);
            if (C\is_empty($rows)) return 'The table is empty';
            $description = 'Found: '.self::encode($rows);
        }
        $total = await self::count($database, $table, $filter);
        if ($total > $show)
            $description .= ' and '.(string)($total - $show).' others';
        return $description;
    }

    private static async function select(
        Connection $database,
        string $table,
        vec<string> $columns,
        dict<string, \HackCompat\Scalar> $data,
        int $limit,
    ): Awaitable<vec<dict<string, mixed>>> {
        $selected =
            Vec\map($columns, $column ==> \Hacklar\Sql::identifier($column));
        $result = await $database->execute(
            \Hacklar\Sql::raw('SELECT ')
                ->then(\Hacklar\Sql::join($selected, \Hacklar\Sql::raw(', ')))
                ->then(\Hacklar\Sql::raw(' FROM '))
                ->then(\Hacklar\Sql::identifier($table))
                ->then(self::where($data, vec[]))
                ->then(\Hacklar\Sql::raw(' LIMIT '))
                ->then(\Hacklar\Sql::integer($limit)),
        );
        return Vec\map($result['rows'], $row ==> dict($row));
    }

    private static function where(
        dict<string, \HackCompat\Scalar> $data,
        vec<\Hacklar\Sql> $extra,
    ): \Hacklar\Sql {
        $clauses = Vec\concat(
            Vec\map_with_key(
                $data,
                ($column, $value) ==> \Hacklar\Sql::compare(
                    $column,
                    \Hacklar\Comparison::EQ,
                    $value,
                ),
            ),
            $extra,
        );
        return C\is_empty($clauses)
            ? \Hacklar\Sql::raw('')
            : \Hacklar\Sql::raw(' WHERE ')->then(\Hacklar\Sql::allOf($clauses));
    }

    public static function encode(mixed $value): string {
        return \json_encode(
            $value,
            \JSON_PRETTY_PRINT | \JSON_UNESCAPED_UNICODE,
        ) as string;
    }
}
