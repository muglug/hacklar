namespace Illuminate\Session;

use namespace HH\Lib\C;
use type HackCompat\Session\SessionHandlerInterface;
use type Hacklar\Clock;

final class ArraySessionHandler implements SessionHandlerInterface {
    use \HackCompat\Session\SessionHandlerLifecycle;
    use \Illuminate\Support\InteractsWithTime;

    // The session data and the time it was written, by session ID.
    protected dict<string, shape('data' => string, 'time' => int)> $storage =
        dict[];
    private Clock $clock;

    // Laravel reads the time from Carbon's global test clock; here the
    // handler takes the clock it reads.
    public function __construct(protected int $minutes, ?Clock $clock = null) {
        $this->clock = $clock ?? new Clock();
    }

    public function validateId(string $id): bool {
        return C\contains_key($this->storage, $id);
    }

    public async function read(string $sessionId): Awaitable<string> {
        $session = $this->storage[$sessionId] ?? null;
        if ($session is null) return '';
        $expiration = $this->calculateExpiration($this->minutes * 60);
        return $session['time'] >= $expiration ? $session['data'] : '';
    }

    public async function write(
        string $sessionId,
        string $data,
    ): Awaitable<bool> {
        $this->storage[$sessionId] =
            shape('data' => $data, 'time' => $this->currentTime());
        return true;
    }

    public async function destroy(string $sessionId): Awaitable<bool> {
        unset($this->storage[$sessionId]);
        return true;
    }

    public async function gc(int $lifetime): Awaitable<int> {
        $expiration = $this->calculateExpiration($lifetime);
        $deletedSessions = 0;
        foreach ($this->storage as $sessionId => $session) {
            if ($session['time'] < $expiration) {
                unset($this->storage[$sessionId]);
                $deletedSessions++;
            }
        }
        return $deletedSessions;
    }

    // Get the expiration time of the session.
    protected function calculateExpiration(int $seconds): int {
        return $this->currentTime() - $seconds;
    }

    protected function currentTime(): int {
        return $this->clock->timestamp();
    }
}
