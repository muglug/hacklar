namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\RedisStore;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Cache/CacheRedisStoreTest.php.
 *
 * Laravel's test doubles the Redis factory; here the store gets a
 * RedisManager over a connection that is never opened. The remaining
 * cases are not in Laravel's file: they run the store and its locks
 * against a real server, in place of the Mockery expectations Laravel's
 * older versions of this test used, and only when TEST_CACHE_REDIS=1
 * (make test-redis sets it). They use a random prefix and never flush,
 * since flush is FLUSHDB.
 */
final class CacheRedisStoreTest extends TestCase {
    public function testGetAndSetPrefix(): void {
        $redis = $this->getRedis();
        self::assertSame('prefix:', $redis->getPrefix());
        $redis->setPrefix('foo');
        self::assertSame('foo', $redis->getPrefix());
        $redis->setPrefix(null);
        self::assertEmpty($redis->getPrefix());
    }

    public async function testItemsCanBeStoredAndRetrieved(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        self::assertTrue(await $store->put('foo', 'bar', 60));
        self::assertSame('bar', await $store->get('foo'));
        self::assertNull(await $store->get('missing'));
        self::assertTrue(await $store->put('number', 5, 60));
        // Numbers are stored plain and read back as strings, as in Laravel.
        self::assertSame('5', await $store->get('number'));
        self::assertTrue(await $store->forever('list', vec[1, 2]));
        self::assertEquals(vec[1, 2], await $store->get('list'));
    }

    public async function testManyAndPutMany(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        self::assertTrue(
            await $store->putMany(dict['foo' => 'bar', 'baz' => 'qux'], 60),
        );
        self::assertEquals(
            dict['foo' => 'bar', 'baz' => 'qux', 'norf' => null],
            await $store->many(vec['foo', 'baz', 'norf']),
        );
    }

    public async function testAddOnlyStoresMissingItems(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        self::assertTrue(await $store->add('foo', 'bar', 60));
        self::assertFalse(await $store->add('foo', 'baz', 60));
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testIncrementDecrementTouchAndForget(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        self::assertSame(1, await $store->increment('counter'));
        self::assertSame(6, await $store->increment('counter', 5));
        self::assertSame(4, await $store->decrement('counter', 2));
        self::assertSame('4', await $store->get('counter'));
        self::assertTrue(await $store->touch('counter', 60));
        self::assertFalse(await $store->touch('missing', 60));
        self::assertTrue(await $store->forget('counter'));
        self::assertFalse(await $store->forget('counter'));
        self::assertNull(await $store->get('counter'));
    }

    public async function testForeverManyAndForgetManyKeys(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        self::assertSame(
            dict['a' => true, 'b' => true],
            await $store->foreverMany(dict['a' => 'one', 'b' => 'two']),
        );
        self::assertSame('one', await $store->get('a'));
        self::assertSame('two', await $store->get('b'));
        self::assertSame(
            vec[true, true, false],
            await $store->forgetManyKeys(vec['a', 'b', 'missing']),
        );
        self::assertNull(await $store->get('a'));
    }

    public async function testLocks(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        $lock = $store->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertFalse(await $store->lock('foo', 10)->acquire());
        self::assertTrue(
            await $store->restoreLock('foo', $lock->owner())
                ->isOwnedByCurrentProcess(),
        );
        self::assertFalse(await $store->lock('foo', 10)->release());
        self::assertTrue(await $lock->refresh(20));
        self::assertTrue(await $lock->release());
        $other = $store->lock('foo');
        self::assertTrue(await $other->acquire());
        await $store->lock('foo')->forceRelease();
        self::assertFalse(await $other->isLocked());
    }

    protected function getRedis(): RedisStore {
        return new RedisStore(
            new RedisManager(
                new \Illuminate\Redis\Connections\Connection(
                    '127.0.0.1',
                    6379,
                    '',
                    '',
                    0,
                    '',
                ),
            ),
            'prefix:',
        );
    }

    // A store on the configured server under a random prefix, or null when
    // the Redis cases are not enabled.
    private function liveStore(): ?RedisStore {
        if (\App\setting('TEST_CACHE_REDIS', '') !== '1') return null;
        return new RedisStore(
            new RedisManager(\App\redis()),
            'cache-store-test-'.\bin2hex(\random_bytes(8)).':',
        );
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_redis_store_test(): Awaitable<void> {
    await (new CacheRedisStoreTest())->run();
}
