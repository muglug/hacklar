namespace Illuminate\Session;

use type HackCompat\Session\SessionHandlerInterface;
use type Illuminate\Contracts\Cache\Store as CacheStore;
use type Hacklar\Redis;

// Laravel's redis session driver goes through the cache's redis store.
// There is no redis cache store here, so the handler also takes a Redis
// connection and stores each session under its own key.
case type SessionCache = Redis | CacheStore;

final class CacheBasedSessionHandler implements SessionHandlerInterface {
    use \HackCompat\Session\SessionHandlerLifecycle;

    public function __construct(
        protected SessionCache $cache,
        protected int $minutes,
    ) {}

    public async function validateId(string $id): Awaitable<bool> {
        $cache = $this->cache;
        if ($cache is Redis)
            return
                (await $cache->command(vec['EXISTS', $this->key($id)])) === 1;
        return (await $cache->get($id)) is nonnull;
    }

    public async function read(string $sessionId): Awaitable<string> {
        $cache = $this->cache;
        if ($cache is Redis) {
            $value = await $cache->command(vec['GET', $this->key($sessionId)]);
        } else {
            $value = await $cache->get($sessionId);
        }
        return $value is string ? $value : '';
    }

    public async function write(
        string $sessionId,
        string $data,
    ): Awaitable<bool> {
        $cache = $this->cache;
        if (!($cache is Redis))
            return await $cache->put($sessionId, $data, $this->minutes * 60);
        return (
            await $cache->command(vec[
                'SET',
                $this->key($sessionId),
                $data,
                'EX',
                (string)($this->minutes * 60),
            ])
        ) ===
            'OK';
    }

    public async function destroy(string $sessionId): Awaitable<bool> {
        $cache = $this->cache;
        if ($cache is Redis) {
            await $cache->command(vec['DEL', $this->key($sessionId)]);
            return true;
        }
        return await $cache->forget($sessionId);
    }

    public async function gc(int $_lifetime): Awaitable<int> {
        return 0;
    }

    public function getCache(): SessionCache {
        return $this->cache;
    }

    private function key(string $sessionId): string {
        return ($this->cache as Redis)->key('{sessions}', $sessionId);
    }
}
