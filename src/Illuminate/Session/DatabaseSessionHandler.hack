namespace Illuminate\Session;

use type Illuminate\Http\Request;
use type Hacklar\{
    Clock,
    Executor,
    RequestAwareSessionStore,
    SessionEntry,
    SessionGarbageCollector,
    SessionUserIdResolver,
    Sql,
    Writes,
};
use type HackCompat\{Scalar};

final class DatabaseSessionHandler
    implements SessionGarbageCollector, RequestAwareSessionStore {
    use \Illuminate\Support\InteractsWithTime;
    const string TABLE = 'lara_session_data';

    private ?Request $request = null;
    private Clock $clock;

    public function __construct(
        private Executor $db,
        private string $table = self::TABLE,
        private bool $recordMetadata = false,
        private ?SessionUserIdResolver $userId = null,
        ?Clock $clock = null,
    ) {
        $this->clock = $clock ?? new Clock();
    }

    public function forRequest(Request $request): this {
        if (!$this->recordMetadata) return $this;
        $handler = clone $this;
        $handler->request = $request;
        return $handler;
    }

    public async function read(string $sessionId): Awaitable<?SessionEntry> {
        $result = await $this->db->execute(
            Sql::raw('SELECT revision, contents FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($sessionId))
                ->then(Sql::raw(' AND expires > '))
                ->then(Sql::value($this->clock->timestamp())),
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
        SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        $fields = $this->getDefaultPayload($entry, $ttl);
        $row = $fields;
        $row['id'] = $id;
        await Writes::insert($this->db, $this->table, vec[$row], $fields);
    }

    private function getDefaultPayload(
        SessionEntry $entry,
        int $ttl,
    ): dict<string, Scalar> {
        $now = $this->clock->timestamp();
        $fields = dict[
            'revision' => $entry['revision'],
            'contents' => $entry['contents'],
            'expires' => $now + $ttl,
        ];
        if (!$this->recordMetadata) return $fields;

        $fields['last_activity'] = $now;
        $request = $this->request;
        if ($request is nonnull) {
            $resolveUserId = $this->userId;
            $fields['user_id'] = $resolveUserId is null
                ? $request->principal
                : $resolveUserId($request);
            $address = $request->remoteAddress;
            $fields['ip_address'] = \filter_var($address, \FILTER_VALIDATE_IP)
                is string
                ? $address
                : null;
            $agent = $request->header('User-Agent') ?? '';
            $utf8 = \mb_convert_encoding($agent, 'UTF-8', 'UTF-8') as string;
            $fields['user_agent'] = \mb_substr($utf8, 0, 500, 'UTF-8')
                as string;
        }
        return $fields;
    }
    public async function destroy(string $sessionId): Awaitable<void> {
        await $this->db->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($sessionId)),
        );
    }

    public async function gc(int $_lifetime): Awaitable<int> {
        $result = await $this->db->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE expires <= '))
                ->then(Sql::value($this->clock->timestamp())),
        );
        return $result['affected'];
    }
}
