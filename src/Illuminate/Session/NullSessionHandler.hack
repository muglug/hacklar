namespace Illuminate\Session;

use type Hacklar\{SessionEntry, SessionStore};

final class NullSessionHandler implements SessionStore {
    use \HackCompat\Session\SessionHandlerLifecycle;
    public function validateId(string $_id): bool {
        return true;
    }

    public async function read(string $sessionId): Awaitable<?SessionEntry> {
        return null;
    }

    public async function write(
        string $_id,
        SessionEntry $_entry,
        int $_ttl,
    ): Awaitable<void> {}

    public async function destroy(string $sessionId): Awaitable<void> {}

    public function gc(int $_lifetime): int {
        return 0;
    }
}
