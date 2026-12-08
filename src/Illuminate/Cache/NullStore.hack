namespace Illuminate\Cache;

use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};

final class NullStore
    extends TaggableStore
    implements CanFlushLocks, LockProvider {
    use RetrievesMultipleKeys;

    public async function get(string $key): Awaitable<mixed> {
        return null;
    }

    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return false;
    }

    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return false;
    }

    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return false;
    }

    public async function forever(string $key, mixed $value): Awaitable<bool> {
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

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        return false;
    }

    public async function forget(string $key): Awaitable<bool> {
        return true;
    }

    public async function flush(): Awaitable<bool> {
        return true;
    }

    public function getPrefix(): string {
        return '';
    }
}
