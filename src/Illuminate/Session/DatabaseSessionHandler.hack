namespace Illuminate\Session;

use type HackCompat\Session\RequestAwareSessionHandler;
use type Illuminate\Http\Request;
use type Hacklar\{Clock, Executor, SessionUserIdResolver, Sql, Writes};
use type HackCompat\{Scalar};

/**
 * Laravel's handler reads the user and the request from its container and
 * runs its queries through the query builder. Here the handler is bound
 * to the request with forRequest, which also gives each request its own
 * existence flag, the user ID comes from the request's principal or a
 * resolver, and the queries are SQL on the connection. $recordMetadata
 * stands in for Laravel's optional container: without it only the
 * payload and last activity are written.
 */
final class DatabaseSessionHandler
    implements ExistenceAwareInterface, RequestAwareSessionHandler {
    use \HackCompat\Session\SessionHandlerLifecycle;
    use \Illuminate\Support\InteractsWithTime;
    const string TABLE = 'lara_session_data';

    private ?Request $request = null;
    private Clock $clock;
    // Whether the session row already exists.
    protected bool $exists = false;

    public function __construct(
        protected Executor $connection,
        protected string $table = self::TABLE,
        protected int $minutes = 120,
        private bool $recordMetadata = false,
        private ?SessionUserIdResolver $userId = null,
        ?Clock $clock = null,
    ) {
        $this->clock = $clock ?? new Clock();
    }

    public function forRequest(Request $request): this {
        $handler = clone $this;
        $handler->request = $request;
        $handler->exists = false;
        return $handler;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function validateId(string $id): Awaitable<bool> {
        return (await $this->find($id)) is nonnull;
    }

    public async function read(string $sessionId): Awaitable<string> {
        $session = await $this->find($sessionId);
        if ($session is null) return '';
        $this->exists = true;
        if ($this->expired($session)) return '';
        $payload = $session['payload'] ?? null;
        if (!($payload is string)) return '';
        $data = \base64_decode($payload, true);
        return $data is string ? $data : '';
    }

    // Determine if the session is expired.
    protected function expired(dict<string, mixed> $session): bool {
        $lastActivity = $session['last_activity'] ?? null;
        return $lastActivity is nonnull &&
            (int)$lastActivity < $this->currentTime() - $this->minutes * 60;
    }

    public async function write(
        string $sessionId,
        string $data,
    ): Awaitable<bool> {
        $payload = $this->getDefaultPayload($data);
        if (!$this->exists) await $this->read($sessionId);
        if ($this->exists) await $this->performUpdate($sessionId, $payload);
        else await $this->performInsert($sessionId, $payload);
        $this->exists = true;
        return true;
    }

    // Laravel catches the duplicate-key error and updates instead; the
    // insert here updates the row on conflict.
    protected async function performInsert(
        string $sessionId,
        dict<string, Scalar> $payload,
    ): Awaitable<void> {
        $row = $payload;
        $row['id'] = $sessionId;
        await Writes::insert(
            $this->connection,
            $this->table,
            vec[$row],
            $payload,
        );
    }

    protected async function performUpdate(
        string $sessionId,
        dict<string, Scalar> $payload,
    ): Awaitable<void> {
        $sql = Sql::raw('UPDATE ')
            ->then(Sql::identifier($this->table))
            ->then(Sql::raw(' SET '));
        $first = true;
        foreach ($payload as $column => $value) {
            if (!$first) $sql = $sql->then(Sql::raw(', '));
            $first = false;
            $sql = $sql->then(Sql::identifier($column))
                ->then(Sql::raw(' = '))
                ->then(Sql::value($value));
        }
        await $this->connection->execute(
            $sql->then(Sql::raw(' WHERE id = '))->then(Sql::value($sessionId)),
        );
    }

    // Get the default payload for the session.
    protected function getDefaultPayload(string $data): dict<string, Scalar> {
        $payload = dict[
            'payload' => \base64_encode($data),
            'last_activity' => $this->currentTime(),
        ];
        if (!$this->recordMetadata) return $payload;
        $this->addUserInformation(inout $payload)
            ->addRequestInformation(inout $payload);
        return $payload;
    }

    // Add the user information to the session payload.
    protected function addUserInformation(
        inout dict<string, Scalar> $payload,
    ): this {
        if ($this->request is nonnull) $payload['user_id'] = $this->userId();
        return $this;
    }

    // Get the currently authenticated user's ID.
    protected function userId(): ?arraykey {
        $request = $this->request;
        if ($request is null) return null;
        $resolve = $this->userId;
        return $resolve is null ? $request->principal : $resolve($request);
    }

    // Add the request information to the session payload.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the handler for chaining. */
    protected function addRequestInformation(
        inout dict<string, Scalar> $payload,
    ): this {
        if ($this->request is null) return $this;
        $payload['ip_address'] = $this->ipAddress();
        $payload['user_agent'] = $this->userAgent();
        return $this;
    }

    // Get the IP address for the current request.
    protected function ipAddress(): ?string {
        $address = $this->request?->ip();
        return $address is nonnull &&
            \filter_var($address, \FILTER_VALIDATE_IP) is string
            ? $address
            : null;
    }

    // Get the user agent for the current request.
    protected function userAgent(): string {
        $agent = $this->request?->header('User-Agent') ?? '';
        $utf8 = \mb_convert_encoding($agent, 'UTF-8', 'UTF-8') as string;
        return \mb_substr($utf8, 0, 500, 'UTF-8') as string;
    }

    public async function destroy(string $sessionId): Awaitable<bool> {
        await $this->connection->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($sessionId)),
        );
        return true;
    }

    public async function gc(int $lifetime): Awaitable<int> {
        $result = await $this->connection->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE last_activity <= '))
                ->then(Sql::value($this->currentTime() - $lifetime)),
        );
        return $result['affected'];
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's setter returns the handler. */
    public function setExists(bool $value): this {
        $this->exists = $value;
        return $this;
    }

    private async function find(string $id): Awaitable<?dict<string, mixed>> {
        $result = await $this->connection->execute(
            Sql::raw('SELECT * FROM ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($id)),
        );
        return $result['rows'][0] ?? null;
    }

    protected function currentTime(): int {
        return $this->clock->timestamp();
    }
}
