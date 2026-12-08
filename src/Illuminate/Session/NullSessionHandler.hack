namespace Illuminate\Session;

use type HackCompat\Session\SessionHandlerInterface;

final class NullSessionHandler implements SessionHandlerInterface {
    use \HackCompat\Session\SessionHandlerLifecycle;

    public function validateId(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ string $id): bool {
        return true;
    }

    public async function read(string $sessionId): Awaitable<string> {
        return '';
    }

    public async function write(
        string $sessionId,
        string $data,
    ): Awaitable<bool> {
        return true;
    }

    public async function destroy(string $sessionId): Awaitable<bool> {
        return true;
    }

    public async function gc(int $lifetime): Awaitable<int> {
        return 0;
    }
}
