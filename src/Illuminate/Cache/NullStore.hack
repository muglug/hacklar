namespace Illuminate\Cache;

use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};

final class NullStore
    extends TaggableStore
    implements CanFlushLocks, LockProvider {
    use RetrievesMultipleKeys;

    public async function get(string $_key): Awaitable<mixed> {
        return null;
    }

    public async function put(
        string $_key,
        mixed $_value,
        int $_seconds,
    ): Awaitable<bool> {
        return false;
    }

    public async function increment(
        string $_key,
        int $_value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return false;
    }

    public async function decrement(
        string $_key,
        int $_value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return false;
    }

    public async function forever(
        string $_key,
        mixed $_value,
    ): Awaitable<bool> {
        return false;
    }

    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): NoLock {
        return new NoLock($name, $seconds, $owner);
    }

    public function restoreLock(string $name, string $owner): NoLock {
        return $this->lock($name, 0, $owner);
    }

    public async function flushLocks(): Awaitable<bool> {
        return true;
    }

    public function hasSeparateLockStore(): bool {
        return false;
    }

    public async function touch(string $_key, int $_seconds): Awaitable<bool> {
        return false;
    }

    public async function forget(string $_key): Awaitable<bool> {
        return true;
    }

    public async function flush(): Awaitable<bool> {
        return true;
    }

    public function getPrefix(): string {
        return '';
    }
}
