namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\MemcachedStore;

/**
 * Port of laravel/framework tests/Cache/CacheMemcachedStoreTest.php.
 *
 * Hack-forced differences:
 * - PHPUnit's Memcached mocks are FakeMemcached, which records each call
 *   and returns the values set on it.
 * - Carbon::setTestNow() is a frozen Hacklar\Clock given to the store.
 * - The lock refresh cases read the CAS token with getWithCasToken(),
 *   since HHVM's extension has no Memcached::GET_EXTENDED.
 * - Store methods are awaited.
 *
 * Added: a refresh by another owner fails without a compare-and-swap.
 * The integration tests (tests/Integration/Cache/Memcached*) need a
 * memcached server, which the test services do not run.
 */
final class CacheMemcachedStoreTest extends TestCase {
    const int NOW = 1700000000;

    private static function clock(): \Hacklar\Clock {
        return new \Hacklar\Clock('UTC', self::NOW);
    }

    public async function testGetReturnsNullWhenNotFound(): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->resultCode = 1;
        $store = new MemcachedStore($memcache, 'foo:');
        self::assertNull(await $store->get('bar'));
        self::assertSame(vec[vec['foo:bar']], $memcache->called('get'));
    }

    public async function testMemcacheValueIsReturned(): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->value = 'bar';
        $store = new MemcachedStore($memcache);
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testMemcacheGetMultiValuesAreReturnedWithCorrectKeys(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->values = vec['fizz', 'buzz', 'norf'];
        $store = new MemcachedStore($memcache, 'foo:');
        self::assertEquals(
            dict['foo' => 'fizz', 'bar' => 'buzz', 'baz' => 'norf'],
            await $store->many(vec['foo', 'bar', 'baz']),
        );
        self::assertSame(
            vec[vec[
                vec['foo:foo', 'foo:bar', 'foo:baz'],
                \Memcached::GET_PRESERVE_ORDER,
            ]],
            $memcache->called('getMulti'),
        );
    }

    public async function testSetMethodProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache, '', self::clock());
        self::assertTrue(await $store->put('foo', 'bar', 60));
        self::assertSame(
            vec[vec['foo', 'bar', self::NOW + 60]],
            $memcache->called('set'),
        );
    }

    public async function testTouchMethodProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache, '', self::clock());
        self::assertTrue(await $store->touch('key', 60));
        self::assertSame(
            vec[vec['key', self::NOW + 60]],
            $memcache->called('touch'),
        );
    }

    public async function testIncrementMethodProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->counter = 5;
        $store = new MemcachedStore($memcache);
        self::assertSame(5, await $store->increment('foo', 5));
        self::assertSame(vec[vec['foo', 5]], $memcache->called('increment'));
    }

    public async function testDecrementMethodProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->counter = 0;
        $store = new MemcachedStore($memcache);
        self::assertSame(0, await $store->decrement('foo', 5));
        self::assertSame(vec[vec['foo', 5]], $memcache->called('decrement'));
    }

    public async function testStoreItemForeverProperlyCallsMemcached(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache);
        self::assertTrue(await $store->forever('foo', 'bar'));
        self::assertSame(vec[vec['foo', 'bar', 0]], $memcache->called('set'));
    }

    public async function testLockAcquireProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache, '', self::clock());
        self::assertTrue(
            await $store->lock('foo', 60 * 60 * 24 * 31, 'owner')->acquire(),
        );
        self::assertSame(
            vec[vec['foo', 'owner', self::NOW + 60 * 60 * 24 * 31]],
            $memcache->called('add'),
        );
    }

    public async function testLockAcquireWithShortDurationProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache);
        self::assertTrue(await $store->lock('foo', 10, 'owner')->acquire());
        self::assertSame(
            vec[vec['foo', 'owner', 10]],
            $memcache->called('add'),
        );
    }

    public async function testLockAcquireWithoutExpirationProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache);
        self::assertTrue(await $store->lock('foo', 0, 'owner')->acquire());
        self::assertSame(vec[vec['foo', 'owner', 0]], $memcache->called('add'));
    }

    public async function testLockRefreshProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->value = 'owner';
        $memcache->casToken = 7.0;
        $store = new MemcachedStore($memcache, '', self::clock());
        self::assertTrue(
            await $store->lock('foo', 10, 'owner')->refresh(60 * 60 * 24 * 31),
        );
        self::assertSame(
            vec[vec[7.0, 'foo', 'owner', self::NOW + 60 * 60 * 24 * 31]],
            $memcache->called('cas'),
        );
    }

    public async function testLockRefreshWithShortDurationProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->value = 'owner';
        $memcache->casToken = 7.0;
        $store = new MemcachedStore($memcache);
        self::assertTrue(await $store->lock('foo', 10, 'owner')->refresh(60));
        self::assertSame(
            vec[vec[7.0, 'foo', 'owner', 60]],
            $memcache->called('cas'),
        );
    }

    public async function testLockRefreshFailsForAnotherOwner(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $memcache->value = 'someone-else';
        $memcache->casToken = 7.0;
        $store = new MemcachedStore($memcache);
        self::assertFalse(await $store->lock('foo', 10, 'owner')->refresh(60));
        self::assertSame(vec[], $memcache->called('cas'));
    }

    public async function testForgetMethodProperlyCallsMemcache(
    ): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache);
        await $store->forget('foo');
        self::assertSame(vec[vec['foo']], $memcache->called('delete'));
    }

    public async function testFlushesCached(): Awaitable<void> {
        $memcache = new FakeMemcached();
        $store = new MemcachedStore($memcache);
        self::assertTrue(await $store->flush());
        self::assertCount(1, $memcache->called('flush'));
    }

    public function testGetAndSetPrefix(): void {
        $store = new MemcachedStore(new \Memcached(), 'bar');
        self::assertSame('bar', $store->getPrefix());
        $store->setPrefix('foo');
        self::assertSame('foo', $store->getPrefix());
        $store->setPrefix(null);
        self::assertSame('', $store->getPrefix());
    }
}

<<__EntryPoint>>
async function laravel_cache_memcached_store_test(): Awaitable<void> {
    await (new CacheMemcachedStoreTest())->run();
}
