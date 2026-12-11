namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\MemcachedLock;

/**
 * Port of laravel/framework tests/Cache/CacheMemcachedLockTest.php. The
 * PHPUnit Memcached stubs are FakeMemcached, and lock methods are awaited.
 */
final class CacheMemcachedLockTest extends TestCase {
    private static function missing(): FakeMemcached {
        $memcached = new FakeMemcached();
        $memcached->value = null;
        $memcached->resultCode = \Memcached::RES_NOTFOUND;
        return $memcached;
    }

    public async function testIsLockedReturnsFalseWhenNotFound(
    ): Awaitable<void> {
        $lock = new MemcachedLock(self::missing(), 'foo', 10, 'owner');
        self::assertFalse(await $lock->isLocked());
    }

    public async function testIsLockedReturnsTrueWhenOwnerIsStored(
    ): Awaitable<void> {
        $memcached = new FakeMemcached();
        $memcached->value = 'owner';
        $memcached->resultCode = \Memcached::RES_SUCCESS;
        $lock = new MemcachedLock($memcached, 'foo', 10, 'owner');
        self::assertTrue(await $lock->isLocked());
    }

    public async function testIsOwnedByNullWhenNotFound(): Awaitable<void> {
        $lock = new MemcachedLock(self::missing(), 'foo', 10, 'owner');
        self::assertTrue(await $lock->isOwnedBy(null));
    }

    public async function testReleaseReturnsFalseWhenNotFound(
    ): Awaitable<void> {
        $memcached = self::missing();
        $lock = new MemcachedLock($memcached, 'foo', 10, 'owner');
        self::assertFalse(await $lock->release());
        self::assertSame(vec[], $memcached->called('delete'));
    }
}

<<__EntryPoint>>
async function laravel_cache_memcached_lock_test(): Awaitable<void> {
    await (new CacheMemcachedLockTest())->run();
}
