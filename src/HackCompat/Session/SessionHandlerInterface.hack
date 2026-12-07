namespace HackCompat\Session;

/**
 * PHP's SessionHandlerInterface, which Laravel's session handlers
 * implement. Handlers here reach databases, caches and Redis through
 * HHVM's async I/O, so read, write, destroy and gc return awaitables.
 * read returns '' for a missing or expired session, as Laravel's do.
 */
interface SessionHandlerInterface {
    public function open(string $savePath, string $sessionName): bool;
    public function close(): bool;
    public function read(string $sessionId): Awaitable<string>;
    public function write(string $sessionId, string $data): Awaitable<bool>;
    public function destroy(string $sessionId): Awaitable<bool>;
    public function gc(int $lifetime): Awaitable<int>;
}
