namespace Illuminate\Database\Query\Processors;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Database\Schema\{
    SchemaColumn,
    SchemaForeignKey,
    SchemaIndex,
    SchemaTable,
    SchemaView,
};

type SchemaListing =
    shape('name' => string, 'path' => ?string, 'default' => bool);

/**
 * Laravel's query post-processor, reduced to what this port uses: the
 * schema builder's introspection rows become typed shapes, and
 * processInsertGetId() runs an insert and reads its id. processSelect and
 * processTypes return the rows unchanged, as Laravel's do.
 */
<<__Sealed(MySqlProcessor::class, SQLiteProcessor::class)>>
class Processor {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function processSelect<TQuery, TRow>(
        TQuery $_query,
        vec<TRow> $results,
    ): vec<TRow> {
        return $results;
    }

    // Runs the insert and returns the auto-increment id, read on the
    // connection that ran it. The sequence names a PostgreSQL sequence in
    // Laravel and is unused here.
    public async function processInsertGetId(
        \Hacklar\Executor $db,
        \Hacklar\Sql $sql,
        ?string $_sequence = null,
    ): Awaitable<int> {
        $lastId = $db->dialect() === \Hacklar\Dialect::MYSQL
            ? \Hacklar\Sql::raw('SELECT LAST_INSERT_ID() AS id')
            : \Hacklar\Sql::raw('SELECT last_insert_rowid() AS id');
        $insert = async (\Hacklar\Executor $executor) ==> {
            await $executor->execute($sql);
            $row = (await $executor->execute($lastId))['rows'][0] ?? dict[];
            return \Hacklar\Value::integer($row['id'] ?? null);
        };
        if ($db is \Illuminate\Database\Connection)
            return await $db->transaction($tx ==> $insert($tx));
        return await $insert($db);
    }

    // PostgreSQL's user-defined types; other drivers' rows pass through.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function processTypes(
        vec<\HackCompat\RawRow> $results,
    ): vec<\HackCompat\RawRow> {
        return $results;
    }

    public function processSchemas(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaListing> {
        return Vec\map(
            $results,
            $result ==> shape(
                'name' => self::text($result['name'] ?? null),
                'path' => self::nullableText($result['path'] ?? null),
                'default' => self::flag($result['default'] ?? null),
            ),
        );
    }

    public function processTables(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaTable> {
        return Vec\map($results, $result ==> {
            $name = self::text($result['name'] ?? null);
            $schema = self::nullableText($result['schema'] ?? null);
            $size = $result['size'] ?? null;
            return shape(
                'name' => $name,
                'schema' => $schema,
                'schema_qualified_name' =>
                    $schema is null ? $name : $schema.'.'.$name,
                'size' =>
                    $size is null ? null : (int)\Hacklar\Value::number($size),
                'comment' => self::nullableText($result['comment'] ?? null),
                'collation' => self::nullableText($result['collation'] ?? null),
                'engine' => self::nullableText($result['engine'] ?? null),
            );
        });
    }

    public function processViews(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaView> {
        return Vec\map($results, $result ==> {
            $name = self::text($result['name'] ?? null);
            $schema = self::nullableText($result['schema'] ?? null);
            return shape(
                'name' => $name,
                'schema' => $schema,
                'schema_qualified_name' =>
                    $schema is null ? $name : $schema.'.'.$name,
                'definition' => self::text($result['definition'] ?? null),
            );
        });
    }

    // Laravel returns the driver's rows; each driver's processor shapes
    // them. The base processor reads rows already in the shape's form.
    public function processColumns(
        vec<\HackCompat\RawRow> $results,
        string $_sql = '',
    ): vec<SchemaColumn> {
        return Vec\map(
            $results,
            $result ==> shape(
                'name' => self::text($result['name'] ?? null),
                'type_name' => self::text($result['type_name'] ?? null),
                'type' => self::text($result['type'] ?? null),
                'collation' => self::nullableText($result['collation'] ?? null),
                'nullable' => self::flag($result['nullable'] ?? null),
                'default' => self::nullableText($result['default'] ?? null),
                'auto_increment' =>
                    self::flag($result['auto_increment'] ?? null),
                'comment' => self::nullableText($result['comment'] ?? null),
                'generation' => null,
            ),
        );
    }

    public function processIndexes(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaIndex> {
        return Vec\map(
            $results,
            $result ==> shape(
                'name' => Str\lowercase(self::text($result['name'] ?? null)),
                'columns' => self::list($result['columns'] ?? null),
                'type' => self::nullableText($result['type'] ?? null),
                'unique' => self::flag($result['unique'] ?? null),
                'primary' => self::flag($result['primary'] ?? null),
            ),
        );
    }

    public function processForeignKeys(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaForeignKey> {
        return Vec\map(
            $results,
            $result ==> shape(
                'name' => self::nullableText($result['name'] ?? null),
                'columns' => self::list($result['columns'] ?? null),
                'foreign_schema' =>
                    self::nullableText($result['foreign_schema'] ?? null),
                'foreign_table' => self::text($result['foreign_table'] ?? null),
                'foreign_columns' =>
                    self::list($result['foreign_columns'] ?? null),
                'on_update' =>
                    Str\lowercase(self::text($result['on_update'] ?? null)),
                'on_delete' =>
                    Str\lowercase(self::text($result['on_delete'] ?? null)),
            ),
        );
    }

    protected static function text(mixed $value): string {
        return self::nullableText($value) ?? '';
    }

    protected static function nullableText(mixed $value): ?string {
        if ($value is null) return null;
        if ($value is string) return $value;
        if ($value is int || $value is float) return (string)$value;
        if ($value is bool) return $value ? '1' : '0';
        throw new \UnexpectedValueException('Expected a text column');
    }

    protected static function flag(mixed $value): bool {
        if ($value is bool) return $value;
        if ($value is null) return false;
        if ($value is string) return $value !== '' && $value !== '0';
        return (int)\Hacklar\Value::number($value) !== 0;
    }

    // A comma-separated column list, as group_concat writes it.
    protected static function list(mixed $value): vec<string> {
        $text = self::nullableText($value);
        return $text is null || $text === '' ? vec[] : Str\split($text, ',');
    }
}
