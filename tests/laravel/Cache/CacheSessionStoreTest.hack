namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\{Clock, SessionSerialization};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\SessionStore;
use type Illuminate\Session\{ArraySessionHandler, Store};

/**
 * Port of laravel/framework tests/Cache/CacheSessionStoreTest.php.
 *
 * Carbon::setTestNow becomes a frozen Hacklar\Clock passed to the store;
 * sub-second steps use advanceMicroseconds. Store methods are async, so
 * each call is awaited. The stdClass value becomes
 * CacheArrayStoreTestObject, since Hack objects have no dynamic
 * properties.
 *
 * Left out:
 * - testStoreItemForeverProperlyStoresInArray: it mocks put on a partial
 *   SessionStore; testItemsNeverExpireWhenStoredForever checks forever
 *   through the real store instead.
 */
final class CacheSessionStoreTest extends TestCase {
    public async function testItemsCanBeSetAndRetrieved(): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        $result = await $store->put('foo', 'bar', 10);
        self::assertTrue($result);
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testCacheTtl(): Awaitable<void> {
        // 2000-01-01 00:00:00.500
        $clock = new Clock('UTC', 946684800);
        $clock->advanceMicroseconds(500000);
        $store = new SessionStore(self::getSession(), '_cache', $clock);
        await $store->put('hello', 'world', 1);

        $clock->advanceMicroseconds(999000);
        self::assertSame('world', await $store->get('hello'));

        $clock->advanceMicroseconds(1000);
        self::assertNull(await $store->get('hello'));
    }

    public async function testMultipleItemsCanBeSetAndRetrieved(
    ): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        $result = await $store->put('foo', 'bar', 10);
        $resultMany =
            await $store->putMany(dict['fizz' => 'buz', 'quz' => 'baz'], 10);
        self::assertTrue($result);
        self::assertTrue($resultMany);
        self::assertEquals(
            dict[
                'foo' => 'bar',
                'fizz' => 'buz',
                'quz' => 'baz',
                'norf' => null,
            ],
            await $store->many(vec['foo', 'fizz', 'quz', 'norf']),
        );
    }

    public async function testItemsCanExpire(): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new SessionStore(self::getSession(), '_cache', $clock);

        await $store->put('foo', 'bar', 10);
        $clock->advance(11);
        $result = await $store->get('foo');

        self::assertNull($result);
    }

    public async function testTouchExtendsTtl(): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new SessionStore(self::getSession(), '_cache', $clock);
        await $store->put('foo', 'bar', 10);

        // Move time forward and touch to extend TTL
        $clock->advance(5);
        self::assertTrue(await $store->touch('foo', 60));

        // Value should still exist past the original expiry
        $clock->advance(10);
        self::assertSame('bar', await $store->get('foo'));

        // Value should expire after the new TTL
        $clock->advance(50);
        self::assertNull(await $store->get('foo'));
    }

    public async function testItemsNeverExpireWhenStoredForever(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new SessionStore(self::getSession(), '_cache', $clock);

        self::assertTrue(await $store->forever('foo', 'bar'));
        $clock->advance(315360000);

        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testValuesCanBeIncremented(): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        await $store->put('foo', 1, 10);
        $result = await $store->increment('foo');
        self::assertEquals(2, $result);
        self::assertEquals(2, await $store->get('foo'));

        $result = await $store->increment('foo', 2);
        self::assertEquals(4, $result);
        self::assertEquals(4, await $store->get('foo'));
    }

    public async function testValuesGetCastedByIncrementOrDecrement(
    ): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        await $store->put('foo', '1', 10);
        $result = await $store->increment('foo');
        self::assertEquals(2, $result);
        self::assertEquals(2, await $store->get('foo'));

        await $store->put('bar', '1', 10);
        $result = await $store->decrement('bar');
        self::assertEquals(0, $result);
        self::assertEquals(0, await $store->get('bar'));
    }

    public async function testIncrementNonNumericValues(): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        await $store->put('foo', 'I am string', 10);
        $result = await $store->increment('foo');
        self::assertEquals(1, $result);
        self::assertEquals(1, await $store->get('foo'));
    }

    public async function testNonExistingKeysCanBeIncremented(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new SessionStore(self::getSession(), '_cache', $clock);
        $result = await $store->increment('foo');
        self::assertEquals(1, $result);
        self::assertEquals(1, await $store->get('foo'));

        // Will be there forever
        $clock->advance(100 * 366 * 86400);
        self::assertEquals(1, await $store->get('foo'));
    }

    public async function testExpiredKeysAreIncrementedLikeNonExistingKeys(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new SessionStore(self::getSession(), '_cache', $clock);

        await $store->put('foo', 999, 10);
        $clock->advance(11);
        $result = await $store->increment('foo');

        self::assertEquals(1, $result);
    }

    public async function testValuesCanBeDecremented(): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        await $store->put('foo', 1, 10);
        $result = await $store->decrement('foo');
        self::assertEquals(0, $result);
        self::assertEquals(0, await $store->get('foo'));

        $result = await $store->decrement('foo', 2);
        self::assertEquals(-2, $result);
        self::assertEquals(-2, await $store->get('foo'));
    }

    public async function testItemsCanBeRemoved(): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        await $store->put('foo', 'bar', 10);
        self::assertTrue(await $store->forget('foo'));
        self::assertNull(await $store->get('foo'));
        self::assertFalse(await $store->forget('foo'));
    }

    public async function testItemsCanBeFlushed(): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        await $store->put('foo', 'bar', 10);
        await $store->put('baz', 'boom', 10);
        $result = await $store->flush();
        self::assertTrue($result);
        self::assertNull(await $store->get('foo'));
        self::assertNull(await $store->get('baz'));
    }

    public function testCacheKey(): void {
        $store = new SessionStore(self::getSession());
        self::assertEmpty($store->getPrefix());
    }

    public function testItemKey(): void {
        $store = new SessionStore(self::getSession(), 'custom_prefix');
        self::assertSame('custom_prefix.foo', $store->itemKey('foo'));
    }

    public async function testValuesAreStoredByReference(): Awaitable<void> {
        $store = new SessionStore(self::getSession());
        $object = new CacheArrayStoreTestObject();
        $object->foo = true;

        await $store->put('object', $object, 10);
        $object->bar = true;

        $retrievedObject = await $store->get('object')
            as CacheArrayStoreTestObject;

        self::assertTrue($retrievedObject->foo);
        self::assertTrue($retrievedObject->bar);
    }

    public async function testCanGetAll(): Awaitable<void> {
        $now = \time();
        $store = new SessionStore(
            self::getSession(),
            '_cache',
            new Clock('UTC', $now),
        );
        await $store->put('foo', 'bar', 10);

        self::assertEquals(
            dict[
                'foo' =>
                    dict['value' => 'bar', 'expiresAt' => (float)($now + 10)],
            ],
            $store->all(),
        );
    }

    private static function getSession(): Store {
        return new Store(
            'name',
            new ArraySessionHandler(10),
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            SessionSerialization::PHP,
        );
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_session_store_test(): Awaitable<void> {
    await (new CacheSessionStoreTest())->run();
}
