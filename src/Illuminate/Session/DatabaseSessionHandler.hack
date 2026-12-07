namespace Illuminate\Session;

use type Hacklar\{SessionGarbageCollector, Sql};

final class DatabaseSessionHandler implements SessionGarbageCollector {
    public function __construct(private \Illuminate\Database\Connection $db) {}
    public async function read(string $id): Awaitable<?\Hacklar\SessionEntry> {
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT revision, contents FROM lara_session_data WHERE id = ',
            )->then(\Hacklar\Sql::value($id))
                ->then(\Hacklar\Sql::raw(' AND expires > '))
                ->then(\Hacklar\Sql::value(\time())),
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
        \Hacklar\SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        $fields = dict[
            'revision' => $entry['revision'],
            'contents' => $entry['contents'],
            'expires' => \time() + $ttl,
        ];
        $row = $fields;
        $row['id'] = $id;
        await \Hacklar\Writes::insert(
            $this->db,
            'lara_session_data',
            vec[$row],
            $fields,
        );
    }
    public async function destroy(string $id): Awaitable<void> {
        await $this->db->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_session_data WHERE id = ')
                ->then(\Hacklar\Sql::value($id)),
        );
    }

    public async function gc(int $_lifetime): Awaitable<int> {
        $result = await $this->db->execute(
            Sql::raw('DELETE FROM lara_session_data WHERE expires <= ')
                ->then(Sql::value(\time())),
        );
        return $result['affected'];
    }
}
