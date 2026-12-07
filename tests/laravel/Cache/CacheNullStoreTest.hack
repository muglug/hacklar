namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\NullStore;

/**
 * Port of laravel/framework tests/Cache/CacheNullStoreTest.php. Store
 * methods are async, so each call is awaited. Nothing is left out.
 */
final class CacheNullStoreTest extends TestCase {
    public async function testItemsCanNotBeCached(): Awaitable<void> {
        $store = new NullStore();
        await $store->put('foo', 'bar', 10);
        self::assertNull(await $store->get('foo'));
    }

    public async function testGetMultipleReturnsMultipleNulls(
    ): Awaitable<void> {
        $store = new NullStore();

        self::assertEquals(
            dict['foo' => null, 'bar' => null],
            await $store->many(vec['foo', 'bar']),
        );
    }

    public async function testIncrementAndDecrementReturnFalse(
    ): Awaitable<void> {
        $store = new NullStore();
        self::assertFalse(await $store->increment('foo'));
        self::assertFalse(await $store->decrement('foo'));
    }

    public async function testTouchReturnsFalse(): Awaitable<void> {
        self::assertFalse(await (new NullStore())->touch('foo', 30));
    }

    public async function testLocksCanBeFlushed(): Awaitable<void> {
        $store = new NullStore();
        self::assertTrue(await $store->flushLocks());
    }

    public function testHasSeparateLockStore(): void {
        $store = new NullStore();
        self::assertFalse($store->hasSeparateLockStore());
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_null_store_test(): Awaitable<void> {
    await (new CacheNullStoreTest())->run();
}
