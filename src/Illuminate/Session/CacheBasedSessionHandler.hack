namespace Illuminate\Session;

use namespace HH\Lib\Str;
use type Illuminate\Contracts\Cache\Store as CacheStore;
use type Hacklar\{Redis, SessionEntry, SessionGarbageCollector};

case type SessionCache = Redis | CacheStore;

final class CacheBasedSessionHandler implements SessionGarbageCollector {
    use \HackCompat\Session\SessionHandlerLifecycle;
    public function __construct(private SessionCache $cache) {}

    public function getCache(): SessionCache {
        return $this->cache;
    }

    private function key(string $id): string {
        $cache = $this->cache;
        return
            $cache is Redis ? $cache->key('{sessions}', $id) : 'session:'.$id;
    }

    public async function validateId(string $id): Awaitable<bool> {
        return (await $this->read($id)) is nonnull;
    }

    public async function read(string $sessionId): Awaitable<?SessionEntry> {
        $cache = $this->cache;
        $key = $this->key($sessionId);
        if (!($cache is Redis)) {
            $entry = await $cache->get($key);
            if (!($entry is dict<_, _>)) return null;
            $revision = $entry['revision'] ?? null;
            $contents = $entry['contents'] ?? null;
            return $revision is string && $contents is string
                ? shape('revision' => $revision, 'contents' => $contents)
                : null;
        }
        $value = await $cache->command(vec['GET', $key]);
        if ($value is null) return null;
        $bytes = $value as string;
        return shape(
            'revision' => Str\slice($bytes, 0, 32),
            'contents' => Str\slice($bytes, 32),
        );
    }
    public async function write(
        string $id,
        SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        $cache = $this->cache;
        $key = $this->key($id);
        if (!($cache is Redis)) {
            invariant(
                await $cache->put($key, $entry, $ttl),
                'Cache session write failed',
            );
            return;
        }
        invariant(
            await $cache->command(vec[
                'SET',
                $key,
                $entry['revision'].$entry['contents'],
                'EX',
                (string)$ttl,
            ]) ===
                'OK',
            'Redis session write failed',
        );
    }
    public async function destroy(string $sessionId): Awaitable<void> {
        $cache = $this->cache;
        $key = $this->key($sessionId);
        if ($cache is Redis) await $cache->command(vec['DEL', $key]);
        else await $cache->forget($key);
    }

    public function gc(int $_lifetime): int {
        return 0;
    }
}
