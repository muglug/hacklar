namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ApcStore, ApcWrapper};

/**
 * Port of laravel/framework tests/Cache/CacheApcStoreTest.php. The PHPUnit
 * mocks of ApcWrapper are a recording subclass that returns the values
 * each test gives it and records each call. Store methods are async, so
 * each call is awaited. testApcWrapperUsesHhvmApc is added: it runs the
 * real wrapper over HHVM's built-in APC.
 */
final class CacheApcStoreTest extends TestCase {
    public async function testGetReturnsNullWhenNotFound(): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper(dict['foobar' => null]);
        $store = new ApcStore($apc, 'foo');
        self::assertNull(await $store->get('bar'));
        self::assertEquals(vec[tuple('get', vec['foobar'])], $apc->calls);
    }

    public async function testAPCValueIsReturned(): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper(dict['foo' => 'bar']);
        $store = new ApcStore($apc);
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testAPCFalseValueIsReturned(): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper(dict['foo' => false]);
        $store = new ApcStore($apc);
        self::assertFalse(await $store->get('foo'));
    }

    public async function testGetMultipleReturnsNullWhenNotFoundAndValueWhenFound(
    ): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper(
            dict['foo' => 'qux', 'bar' => null, 'baz' => 'norf'],
        );
        $store = new ApcStore($apc);
        self::assertEquals(
            dict['foo' => 'qux', 'bar' => null, 'baz' => 'norf'],
            await $store->many(vec['foo', 'bar', 'baz']),
        );
        self::assertSame(3, \HH\Lib\C\count($apc->calls));
    }

    public async function testSetMethodProperlyCallsAPC(): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper();
        $store = new ApcStore($apc);
        self::assertTrue(await $store->put('foo', 'bar', 60));
        self::assertEquals(
            vec[tuple('put', vec['foo', 'bar', 60])],
            $apc->calls,
        );
    }

    public async function testSetMultipleMethodProperlyCallsAPC(
    ): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper();
        $store = new ApcStore($apc);
        $result = await $store->putMany(
            dict['foo' => 'bar', 'baz' => 'qux', 'bar' => 'norf'],
            60,
        );
        self::assertTrue($result);
        self::assertEquals(
            vec[
                tuple('put', vec['foo', 'bar', 60]),
                tuple('put', vec['baz', 'qux', 60]),
                tuple('put', vec['bar', 'norf', 60]),
            ],
            $apc->calls,
        );
    }

    public async function testIncrementMethodProperlyCallsAPC(
    ): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper();
        $store = new ApcStore($apc);
        await $store->increment('foo', 5);
        self::assertEquals(vec[tuple('increment', vec['foo', 5])], $apc->calls);
    }

    public async function testDecrementMethodProperlyCallsAPC(
    ): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper();
        $store = new ApcStore($apc);
        await $store->decrement('foo', 5);
        self::assertEquals(vec[tuple('decrement', vec['foo', 5])], $apc->calls);
    }

    public async function testStoreItemForeverProperlyCallsAPC(
    ): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper();
        $store = new ApcStore($apc);
        self::assertTrue(await $store->forever('foo', 'bar'));
        self::assertEquals(
            vec[tuple('put', vec['foo', 'bar', 0])],
            $apc->calls,
        );
    }

    public async function testForgetMethodProperlyCallsAPC(): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper();
        $store = new ApcStore($apc);
        self::assertTrue(await $store->forget('foo'));
        self::assertEquals(vec[tuple('delete', vec['foo'])], $apc->calls);
    }

    public async function testTouchMethodProperlyCallsAPC(): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper(dict['key' => 'bar']);
        self::assertTrue(await (new ApcStore($apc))->touch('key', 60));
        self::assertEquals(
            vec[tuple('get', vec['key']), tuple('put', vec['key', 'bar', 60])],
            $apc->calls,
        );
    }

    public async function testFlushesCached(): Awaitable<void> {
        $apc = new CacheApcStoreTestWrapper();
        $store = new ApcStore($apc);
        self::assertTrue(await $store->flush());
        self::assertEquals(vec[tuple('flush', vec[])], $apc->calls);
    }

    public async function testApcWrapperUsesHhvmApc(): Awaitable<void> {
        $store = new ApcStore(new ApcWrapper(), 'laravel-apc-test:');
        self::assertTrue(await $store->put('counter', 1, 60));
        self::assertSame(1, await $store->get('counter'));
        self::assertSame(6, await $store->increment('counter', 5));
        self::assertSame(4, await $store->decrement('counter', 2));
        self::assertFalse(await $store->increment('missing'));
        self::assertTrue(await $store->forget('counter'));
        self::assertNull(await $store->get('counter'));
        $lock = $store->lock('job', 10);
        self::assertTrue(await $lock->acquire());
        self::assertFalse(await $store->lock('job', 10)->acquire());
        self::assertTrue(await $lock->release());
    }
}

// The recording stand-in for PHPUnit's ApcWrapper mock.
final class CacheApcStoreTestWrapper extends ApcWrapper {
    public vec<(string, vec<mixed>)> $calls = vec[];

    public function __construct(private dict<string, mixed> $values = dict[]) {}

    <<__Override>>
    public function get(string $key): mixed {
        $this->calls[] = tuple('get', vec[$key]);
        return $this->values[$key] ?? null;
    }

    <<__Override>>
    public function put(string $key, mixed $value, int $seconds): bool {
        $this->calls[] = tuple('put', vec[$key, $value, $seconds]);
        return true;
    }

    <<__Override>>
    public function increment(string $key, int $value): \Hacklar\CacheCounter {
        $this->calls[] = tuple('increment', vec[$key, $value]);
        return false;
    }

    <<__Override>>
    public function decrement(string $key, int $value): \Hacklar\CacheCounter {
        $this->calls[] = tuple('decrement', vec[$key, $value]);
        return false;
    }

    <<__Override>>
    public function delete(string $key): bool {
        $this->calls[] = tuple('delete', vec[$key]);
        return true;
    }

    <<__Override>>
    public function flush(): bool {
        $this->calls[] = tuple('flush', vec[]);
        return true;
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_apc_store_test(): Awaitable<void> {
    await (new CacheApcStoreTest())->run();
}
