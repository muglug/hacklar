namespace Illuminate\Session;

use type HackCompat\Session\SessionHandlerInterface;
use type Illuminate\Contracts\Cache\Repository;

final class CacheBasedSessionHandler implements SessionHandlerInterface {
    use \HackCompat\Session\SessionHandlerLifecycle;

    public function __construct(
        protected Repository $cache,
        protected int $minutes,
    ) {}

    public async function validateId(string $id): Awaitable<bool> {
        return await $this->cache->has($id);
    }

    public async function read(string $sessionId): Awaitable<string> {
        $value = await $this->cache->get($sessionId, '');
        return $value is string ? $value : '';
    }

    public function write(string $sessionId, string $data): Awaitable<bool> {
        return $this->cache->put($sessionId, $data, $this->minutes * 60);
    }

    public function destroy(string $sessionId): Awaitable<bool> {
        return $this->cache->forget($sessionId);
    }

    public async function gc(int $lifetime): Awaitable<int> {
        return 0;
    }

    public function getCache(): Repository {
        return $this->cache;
    }
}
