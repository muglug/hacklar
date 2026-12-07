namespace Illuminate\Session;

use namespace HH\Lib\C;
use type Hacklar\{Clock, SessionEntry, SessionGarbageCollector};

final class ArraySessionHandler implements SessionGarbageCollector {
    use \HackCompat\Session\SessionHandlerLifecycle;
    use \Illuminate\Support\InteractsWithTime;
    private dict<string, shape(
        'entry' => SessionEntry,
        'written' => int,
        'expires' => int,
    )> $storage = dict[];
    private Clock $clock;

    public function __construct(?Clock $clock = null) {
        $this->clock = $clock ?? new Clock();
    }

    public function validateId(string $id): bool {
        return C\contains_key($this->storage, $id);
    }

    public async function read(string $sessionId): Awaitable<?SessionEntry> {
        $session = $this->storage[$sessionId] ?? null;
        return $session is nonnull &&
            $session['expires'] >= $this->clock->timestamp()
            ? $session['entry']
            : null;
    }

    public async function write(
        string $id,
        SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        $now = $this->clock->timestamp();
        $this->storage[$id] = shape(
            'entry' => $entry,
            'written' => $now,
            'expires' => $now + $ttl,
        );
    }

    public async function destroy(string $sessionId): Awaitable<void> {
        unset($this->storage[$sessionId]);
    }

    public function gc(int $lifetime): int {
        $now = $this->clock->timestamp();
        $cutoff = $this->calculateExpiration($lifetime);
        $deleted = 0;
        foreach ($this->storage as $id => $session) {
            if ($session['written'] < $cutoff || $session['expires'] < $now) {
                unset($this->storage[$id]);
                $deleted++;
            }
        }
        return $deleted;
    }

    // The write time before which a session of this lifetime has expired.
    protected function calculateExpiration(int $seconds): int {
        return $this->clock->timestamp() - $seconds;
    }
}
