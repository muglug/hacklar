namespace Illuminate\Database\Query\Processors;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Database\Schema\{SchemaColumn, SchemaIndex};

<<__Sealed(MariaDbProcessor::class)>>
class MySqlProcessor extends Processor {
    // Each row's column_name, from an information_schema column listing.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function processColumnListing(
        vec<\HackCompat\RawRow> $results,
    ): vec<string> {
        return Vec\map(
            $results,
            $result ==> self::text($result['column_name'] ?? null),
        );
    }

    <<__Override>>
    public function processColumns(
        vec<\HackCompat\RawRow> $results,
        string $_sql = '',
    ): vec<SchemaColumn> {
        return Vec\map($results, $result ==> {
            $extra = self::text($result['extra'] ?? null);
            $expression = self::nullableText($result['expression'] ?? null);
            $comment = self::nullableText($result['comment'] ?? null);
            $type = null;
            if ($extra === 'STORED GENERATED') $type = 'stored';
            else if ($extra === 'VIRTUAL GENERATED') $type = 'virtual';
            return shape(
                'name' => self::text($result['name'] ?? null),
                'type_name' => self::text($result['type_name'] ?? null),
                'type' => self::text($result['type'] ?? null),
                'collation' => self::nullableText($result['collation'] ?? null),
                'nullable' => ($result['nullable'] ?? null) === 'YES',
                'default' => self::nullableText($result['default'] ?? null),
                'auto_increment' => $extra === 'auto_increment',
                'comment' => $comment === '' ? null : $comment,
                'generation' => $expression is null || $expression === ''
                    ? null
                    : shape('type' => $type ?? '', 'expression' => $expression),
            );
        });
    }

    <<__Override>>
    public function processIndexes(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaIndex> {
        return Vec\map($results, $result ==> {
            $name = Str\lowercase(self::text($result['name'] ?? null));
            return shape(
                'name' => $name,
                'columns' => self::list($result['columns'] ?? null),
                'type' => Str\lowercase(self::text($result['type'] ?? null)),
                'unique' => self::flag($result['unique'] ?? null),
                'primary' => $name === 'primary',
            );
        });
    }
}
