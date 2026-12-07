namespace Laravel\Feature;

use namespace HH\Lib\C;
final class SqlFeatureStore implements \Laravel\Feature\FeatureStore {
    public function __construct(private \Hacklar\Executor $db) {}
    public async function read(string $global, string $id): Awaitable<?string> {
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT enabled,contents FROM lara_features WHERE ',
            )
                ->then(\Hacklar\Sql::inList('id', vec[$global, $id]))
                ->then(\Hacklar\Sql::raw(' ORDER BY CASE WHEN id = '))
                ->then(\Hacklar\Sql::value($id))
                ->then(\Hacklar\Sql::raw(' THEN 0 ELSE 1 END LIMIT 1')),
        );
        $row = $result['rows'][0] ?? null;
        return $row is null ? null : self::contents($row);
    }

    public async function readExact(
        vec<string> $ids,
    ): Awaitable<dict<string, string>> {
        if (C\is_empty($ids)) return dict[];
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT id,enabled,contents FROM lara_features WHERE ',
            )
                ->then(\Hacklar\Sql::inList('id', $ids)),
        );
        $stored = dict[];
        foreach ($result['rows'] as $row)
            $stored[($row['id'] ?? null) as string] = self::contents($row);
        return $stored;
    }

    private static function contents(\HackCompat\RawRow $row): string {
        $json = $row['contents'] ?? null;
        return $json is string
            ? $json
            : (
                \Hacklar\Value::integer($row['enabled'] ?? null) === 1
                    ? 'true'
                    : 'false'
            );
    }
    public async function write(
        string $id,
        string $json,
        bool $active,
        bool $replace,
    ): Awaitable<void> {
        $fields = dict['contents' => $json, 'enabled' => (int)$active];
        await \Hacklar\Writes::insert(
            $this->db,
            'lara_features',
            vec[\HH\Lib\Dict\merge(dict['id' => $id], $fields)],
            $replace ? $fields : dict['id' => $id],
        );
    }
    public async function forget(string $id): Awaitable<void> {
        await $this->db->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_features WHERE id = ')->then(
                \Hacklar\Sql::value($id),
            ),
        );
    }
}
