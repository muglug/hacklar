namespace Illuminate\Database\Query\Processors;

use namespace HH\Lib\{C, Dict, Math, Regex, Str, Vec};
use type Illuminate\Database\Schema\{
    SchemaColumn,
    SchemaForeignKey,
    SchemaIndex,
};

/**
 * Laravel's SQLite processor. Collations and generated column expressions
 * are read from the table's CREATE statement, as Laravel does, with the
 * column name escaped for the pattern.
 */
final class SQLiteProcessor extends Processor {
    <<__Override>>
    public function processColumns(
        vec<\HackCompat\RawRow> $results,
        string $sql = '',
    ): vec<SchemaColumn> {
        $hasPrimaryKey = Math\sum(Vec\map(
            $results,
            $result ==> self::flag($result['primary'] ?? null) ? 1 : 0,
        )) ===
            1;
        return Vec\map($results, $result ==> {
            $name = self::text($result['name'] ?? null);
            $type = Str\lowercase(self::text($result['type'] ?? null));
            $safe = \preg_quote($name, '/');
            $collation = self::firstGroup(
                '/\\b'.
                $safe.
                '\\b[^,(]+(?:\\([^()]+\\)[^,]*)?(?:(?:default|check|as)\\s*(?:\\(.*?\\))?[^,]*)*collate\\s+["\\\'`]?(\\w+)/i',
                $sql,
            );
            $collation = $collation is null ? null : Str\lowercase($collation);
            $extra = (int)\Hacklar\Value::number($result['extra'] ?? 0);
            $isGenerated = $extra === 2 || $extra === 3;
            $expression = null;
            if ($isGenerated) {
                $expression = self::firstGroup(
                    '/\\b'.
                    $safe.
                    '\\b[^,]+\\s+as\\s+\\(((?:[^()]+|\\((?:[^()]+|\\([^()]*\\))*\\))*)\\)/i',
                    $sql,
                );
            }
            $paren = Str\search($type, '(');
            return shape(
                'name' => $name,
                'type_name' =>
                    $paren is null ? $type : Str\slice($type, 0, $paren),
                'type' => $type,
                'collation' => $collation,
                'nullable' => self::flag($result['nullable'] ?? null),
                'default' => self::nullableText($result['default'] ?? null),
                'auto_increment' => $hasPrimaryKey &&
                    self::flag($result['primary'] ?? null) &&
                    $type === 'integer',
                'comment' => null,
                'generation' => $isGenerated
                    ? shape(
                        'type' => $extra === 3 ? 'stored' : 'virtual',
                        'expression' => $expression,
                    )
                    : null,
            );
        });
    }

    <<__Override>>
    public function processIndexes(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaIndex> {
        $indexes = Vec\map(
            $results,
            $result ==> shape(
                'name' => Str\lowercase(self::text($result['name'] ?? null)),
                'columns' => self::list($result['columns'] ?? null),
                'type' => null,
                'unique' => self::flag($result['unique'] ?? null),
                'primary' => self::flag($result['primary'] ?? null),
            ),
        );
        if (C\count(Vec\filter($indexes, $index ==> $index['primary'])) > 1)
            $indexes =
                Vec\filter($indexes, $index ==> $index['name'] !== 'primary');
        return $indexes;
    }

    <<__Override>>
    public function processForeignKeys(
        vec<\HackCompat\RawRow> $results,
    ): vec<SchemaForeignKey> {
        return Vec\map(
            parent::processForeignKeys($results),
            $key ==> {
                $key['name'] = null;
                return $key;
            },
        );
    }

    // The first capture group of the pattern's first match, or null.
    private static function firstGroup(
        string $pattern,
        string $subject,
    ): ?string {
        $matches = null;
        /* HAKANA_IGNORE[NonLiteralRegex] Patterns built as Laravel builds them. */
        if (\preg_match_with_matches($pattern, $subject, inout $matches) !== 1)
            return null;
        $groups = Dict\map(
            $matches as KeyedContainer<_, _>,
            $group ==> (string)$group,
        );
        return $groups[1] ?? null;
    }
}
