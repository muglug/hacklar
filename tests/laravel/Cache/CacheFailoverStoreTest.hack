namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, CacheManager, FailoverStore};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Cache\CanFlushLocks;

/**
 * Port of laravel/framework tests/Cache/CacheFailoverStoreTest.php.
 *
 * The CacheManager double becomes a real CacheManager whose array stores
 * "store-a" and "store-b" the failover store resolves by name; the test
 * reads each ArrayStore's locks through the manager.
 */
final class CacheFailoverStoreTest extends TestCase {
    public function testImplementsCanFlushLocks(): void {
        $store = self::makeFailoverStore(vec[]);
        self::assertInstanceOf(CanFlushLocks::class, $store);
    }

    public async function testFlushLocksCallsFlushLocksOnAllBackingStores(
    ): Awaitable<void> {
        $cache = self::manager();
        $storeA = $cache->store('store-a')->getStore() as ArrayStore;
        $storeB = $cache->store('store-b')->getStore() as ArrayStore;
        await $storeA->lock('lock-a', 60)->acquire();
        await $storeB->lock('lock-b', 60)->acquire();
        self::assertNotEmpty($storeA->locks);
        self::assertNotEmpty($storeB->locks);

        $failover = new FailoverStore($cache, null, vec['store-a', 'store-b']);
        $result = await $failover->flushLocks();

        self::assertTrue($result);
        self::assertEmpty($storeA->locks);
        self::assertEmpty($storeB->locks);
    }

    public async function testFlushLocksReturnsTrueWhenNoStoreSupportsIt(
    ): Awaitable<void> {
        $store = self::makeFailoverStore(vec[]);
        self::assertTrue(await $store->flushLocks());
    }

    private static function manager(): CacheManager {
        return new CacheManager(
            new Container(),
            shape(
                'default' => 'store-a',
                'stores' => dict[
                    'store-a' => shape('driver' => 'array'),
                    'store-b' => shape('driver' => 'array'),
                ],
            ),
        );
    }

    private static function makeFailoverStore(
        vec<string> $stores,
    ): FailoverStore {
        return new FailoverStore(self::manager(), null, $stores);
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_failover_store_test(): Awaitable<void> {
    await (new CacheFailoverStoreTest())->run();
}
