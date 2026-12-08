namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{NullStore, Repository};

/**
 * Port of laravel/framework tests/Integration/Cache/NoLockTest.php.
 *
 * The 'null' default store becomes a Repository over a NullStore. Hack's
 * Lock::get() and block() require a callback, so the callback-less get()
 * is acquire() and block(1) without a callback runs one returning true.
 */
final class NoLockTest extends TestCase {
    public async function testLocksCanAlwaysBeAcquiredAndReleased(
    ): Awaitable<void> {
        $cache = new Repository(new NullStore());
        await $cache->lock('foo')->forceRelease();

        $lock = $cache->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertTrue(await $cache->lock('foo', 10)->acquire());
        self::assertTrue(await $lock->release());
        self::assertTrue(await $lock->release());
    }

    public async function testLocksCanBlockForSeconds(): Awaitable<void> {
        $cache = new Repository(new NullStore());
        await $cache->lock('foo')->forceRelease();
        self::assertSame(
            'taylor',
            await $cache->lock('foo', 10)->block(1, async () ==> 'taylor'),
        );

        await $cache->lock('foo')->forceRelease();
        self::assertTrue(
            await $cache->lock('foo', 10)->block(1, async () ==> true),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_no_lock_test(): Awaitable<void> {
    await (new NoLockTest())->run();
}
