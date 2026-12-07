namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, MemoizedStore, NullStore, Repository};
use type Illuminate\Contracts\Cache\Store;

/**
 * Port of laravel/framework tests/Cache/CacheMemoizedStoreTest.php.
 *
 * Carbon::setTestNow becomes a frozen Hacklar\Clock on the ArrayStore.
 * testFlushLocksThrowsWhenUnderlyingStoreDoesNotSupportIt uses
 * CacheMemoizedStoreTestStore, a store without lock flushing, in place of
 * the APC store, which is not ported. Nothing is left out.
 */
final class CacheMemoizedStoreTest extends TestCase {
    public async function testTouchExtendsTtl(): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new MemoizedStore(
            'test',
            new Repository(new ArrayStore(false, $clock)),
        );

        await $store->put('foo', 'bar', 30);
        await $store->touch('foo', 60);

        $clock->advance(45);

        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testLocksCanBeFlushedWhenUnderlyingStoreSupportsIt(
    ): Awaitable<void> {
        $store = new MemoizedStore('test', new Repository(new ArrayStore()));

        self::assertTrue(await $store->flushLocks());
    }

    public async function testFlushLocksThrowsWhenUnderlyingStoreDoesNotSupportIt(
    ): Awaitable<void> {
        $store = new MemoizedStore(
            'test',
            new Repository(new CacheMemoizedStoreTestStore()),
        );
        await self::assertThrowsAsync(
            \BadMethodCallException::class,
            () ==> $store->flushLocks(),
        );
    }

    public function testHasSeparateLockStoreDelegatestoUnderlyingStore(): void {
        $withSeparate =
            new MemoizedStore('test', new Repository(new ArrayStore()));
        self::assertTrue($withSeparate->hasSeparateLockStore());

        $withoutSeparate =
            new MemoizedStore('test', new Repository(new NullStore()));
        self::assertFalse($withoutSeparate->hasSeparateLockStore());
    }
}

// A store that supports neither locks nor lock flushing, like the APC
// store.
final class CacheMemoizedStoreTestStore implements Store {
    public async function get(string $_key): Awaitable<mixed> {
        return null;
    }

    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        return \HH\Lib\Dict\fill_keys($keys, null);
    }

    public async function put(
        string $_key,
        mixed $_value,
        int $_seconds,
    ): Awaitable<bool> {
        return false;
    }

    public async function putMany(
        dict<string, mixed> $_values,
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

    public async function touch(string $_key, int $_seconds): Awaitable<bool> {
        return false;
    }

    public async function forget(string $_key): Awaitable<bool> {
        return false;
    }

    public async function flush(): Awaitable<bool> {
        return false;
    }

    public function getPrefix(): string {
        return '';
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_memoized_store_test(): Awaitable<void> {
    await (new CacheMemoizedStoreTest())->run();
}
