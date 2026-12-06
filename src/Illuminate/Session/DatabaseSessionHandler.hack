namespace Illuminate\Session;

use namespace HH\Lib\Str;
final class DatabaseSessionHandler implements \Lara\SessionStore {
    public function __construct(private \Illuminate\Database\Connection $db) {}
    public async function read(string $id): Awaitable<?\Lara\SessionEntry> {
        $result = await $this->db->execute(
            \Lara\Sql::raw(
                'SELECT revision, contents FROM lara_session_data WHERE id = ',
            )->then(\Lara\Sql::value($id))
                ->then(\Lara\Sql::raw(' AND expires > '))
                ->then(\Lara\Sql::value(\time())),
        );
        $row = $result['rows'][0] ?? null;
        return $row is null
            ? null
            : shape(
                'revision' => ($row['revision'] ?? null) as string,
                'contents' => ($row['contents'] ?? null) as string,
            );
    }
    public async function write(
        string $id,
        \Lara\SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        $fields = dict[
            'revision' => $entry['revision'],
            'contents' => $entry['contents'],
            'expires' => \time() + $ttl,
        ];
        $row = $fields;
        $row['id'] = $id;
        await \Lara\Writes::insert(
            $this->db,
            'lara_session_data',
            vec[$row],
            $fields,
        );
    }
    public async function destroy(string $id): Awaitable<void> {
        await $this->db->execute(
            \Lara\Sql::raw('DELETE FROM lara_session_data WHERE id = ')->then(
                \Lara\Sql::value($id),
            ),
        );
    }
}
