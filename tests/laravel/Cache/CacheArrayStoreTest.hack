namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\ArrayStore;

/**
 * Port of laravel/framework tests/Cache/CacheArrayStoreTest.php.
 *
 * Carbon::setTestNow becomes a frozen Hacklar\Clock passed to the store;
 * sub-second steps use advanceMicroseconds. Store methods are async, so
 * each call is awaited. Lock::get() without a callback is acquire(). The
 * stdClass values become CacheArrayStoreTestObject, a small class with
 * public fields, because Hack objects have no dynamic properties, and the
 * Carbon value in testCanGetAllWhenSerialized is that object too.
 *
 * Left out:
 * - testStoreItemForeverProperlyStoresInArray: it mocks put on a partial
 *   ArrayStore; testItemsNeverExpireWhenStoredForever checks forever
 *   through the real store instead.
 */
final class CacheArrayStoreTest extends TestCase {
    public async function testItemsCanBeSetAndRetrieved(): Awaitable<void> {
        $store = new ArrayStore();
        $result = await $store->put('foo', 'bar', 10);
        self::assertTrue($result);
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testCacheTtl(): Awaitable<void> {
        // 2000-01-01 00:00:00.500
        $clock = new Clock('UTC', 946684800);
        $clock->advanceMicroseconds(500000);
        $store = new ArrayStore(false, $clock);
        await $store->put('hello', 'world', 1);

        $clock->advanceMicroseconds(999000);
        self::assertSame('world', await $store->get('hello'));

        $clock->advanceMicroseconds(1000);
        self::assertNull(await $store->get('hello'));
    }

    public async function testMultipleItemsCanBeSetAndRetrieved(
    ): Awaitable<void> {
        $store = new ArrayStore();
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
        $store = new ArrayStore(false, $clock);

        await $store->put('foo', 'bar', 10);
        $clock->advance(11);
        $result = await $store->get('foo');

        self::assertNull($result);
    }

    public async function testItemsNeverExpireWhenStoredForever(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);

        self::assertTrue(await $store->forever('foo', 'bar'));
        $clock->advance(315360000);

        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testTouchExtendsTtl(): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);

        await $store->put('key', 'value', 30);
        await $store->touch('key', 60);

        $clock->advance(45);

        self::assertSame('value', await $store->get('key'));
    }

    public async function testTouchDoesNotRestoreExpiredItem(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);
        await $store->put('key', 'value', 30);

        $clock->advance(30);

        self::assertFalse(await $store->touch('key', 60));
        self::assertNull(await $store->get('key'));
    }

    public async function testTouchDoesNotTreatDotsInMissingKeysAsStoragePath(
    ): Awaitable<void> {
        $store = new ArrayStore();
        await $store->put('profile', dict['name' => 'value'], 30);

        self::assertFalse(await $store->touch('profile.value', 60));
        self::assertFalse(await $store->touch('profile.expiresAt', 60));
        self::assertFalse(await $store->touch('profile.value.name', 60));

        self::assertSame(vec['profile'], \HH\Lib\Vec\keys($store->all()));
    }

    public async function testTouchExtendsTtlOfKeyContainingDots(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);

        await $store->put('profile.name', 'value', 30);
        await $store->touch('profile.name', 60);

        $clock->advance(45);

        self::assertSame('value', await $store->get('profile.name'));
    }

    public async function testValuesCanBeIncremented(): Awaitable<void> {
        $store = new ArrayStore();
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
        $store = new ArrayStore();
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
        $store = new ArrayStore();
        await $store->put('foo', 'I am string', 10);
        $result = await $store->increment('foo');
        self::assertEquals(1, $result);
        self::assertEquals(1, await $store->get('foo'));
    }

    public async function testNonExistingKeysCanBeIncremented(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);
        $result = await $store->increment('foo');
        self::assertEquals(1, $result);
        self::assertEquals(1, await $store->get('foo'));

        // Will be there forever
        $clock->advance(10 * 366 * 86400);
        self::assertEquals(1, await $store->get('foo'));
    }

    public async function testExpiredKeysAreIncrementedLikeNonExistingKeys(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);

        await $store->put('foo', 999, 10);
        $clock->advance(11);
        $result = await $store->increment('foo');

        self::assertEquals(1, $result);
    }

    public async function testValuesCanBeDecremented(): Awaitable<void> {
        $store = new ArrayStore();
        await $store->put('foo', 1, 10);
        $result = await $store->decrement('foo');
        self::assertEquals(0, $result);
        self::assertEquals(0, await $store->get('foo'));

        $result = await $store->decrement('foo', 2);
        self::assertEquals(-2, $result);
        self::assertEquals(-2, await $store->get('foo'));
    }

    public async function testItemsCanBeRemoved(): Awaitable<void> {
        $store = new ArrayStore();
        await $store->put('foo', 'bar', 10);
        self::assertTrue(await $store->forget('foo'));
        self::assertNull(await $store->get('foo'));
        self::assertFalse(await $store->forget('foo'));
    }

    public async function testItemsCanBeFlushed(): Awaitable<void> {
        $store = new ArrayStore();
        await $store->put('foo', 'bar', 10);
        await $store->put('baz', 'boom', 10);
        $result = await $store->flush();
        self::assertTrue($result);
        self::assertNull(await $store->get('foo'));
        self::assertNull(await $store->get('baz'));
    }

    public async function testLocksCanBeFlushed(): Awaitable<void> {
        $store = new ArrayStore();
        await $store->lock('foo', 10)->acquire();
        await $store->lock('bar', 10)->acquire();
        $result = await $store->flushLocks();
        self::assertTrue($result);
        self::assertNull(await $store->get('foo'));
        self::assertNull(await $store->get('bar'));
        self::assertEmpty($store->locks);
    }

    public function testCacheKey(): void {
        $store = new ArrayStore();
        self::assertEmpty($store->getPrefix());
    }

    public async function testCannotAcquireLockTwice(): Awaitable<void> {
        $store = new ArrayStore();
        $lock = $store->lock('foo', 10);

        self::assertTrue(await $lock->acquire());
        self::assertFalse(await $lock->acquire());
    }

    public async function testCanAcquireLockAgainAfterExpiry(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);
        $lock = $store->lock('foo', 10);
        await $lock->acquire();
        $clock->advance(10);

        self::assertTrue(await $lock->acquire());
    }

    public async function testLockExpirationLowerBoundary(): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);
        $lock = $store->lock('foo', 10);
        await $lock->acquire();
        $clock->advance(10);
        $clock->advanceMicroseconds(-1);

        self::assertFalse(await $lock->acquire());
    }

    public async function testLockWithNoExpirationNeverExpires(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);
        $lock = $store->lock('foo');
        await $lock->acquire();
        $clock->advance(100 * 366 * 86400);

        self::assertFalse(await $lock->acquire());
    }

    public async function testCanAcquireLockAfterRelease(): Awaitable<void> {
        $store = new ArrayStore();
        $lock = $store->lock('foo', 10);
        await $lock->acquire();

        self::assertTrue(await $lock->release());
        self::assertTrue(await $lock->acquire());
    }

    public async function testAnotherOwnerCannotReleaseLock(): Awaitable<void> {
        $store = new ArrayStore();
        $owner = $store->lock('foo', 10);
        $wannabeOwner = $store->lock('foo', 10);
        await $owner->acquire();

        self::assertFalse(await $wannabeOwner->release());
    }

    public async function testAnotherOwnerCanForceReleaseALock(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $owner = $store->lock('foo', 10);
        $wannabeOwner = $store->lock('foo', 10);
        await $owner->acquire();
        await $wannabeOwner->forceRelease();

        self::assertTrue(await $wannabeOwner->acquire());
    }

    public async function testValuesAreNotStoredByReference(): Awaitable<void> {
        $store = new ArrayStore(true);
        $object = new CacheArrayStoreTestObject();
        $object->foo = true;

        await $store->put('object', $object, 10);
        $object->bar = true;

        $retrievedObject = await $store->get('object')
            as CacheArrayStoreTestObject;

        self::assertTrue($retrievedObject->foo);
        self::assertFalse($retrievedObject->bar);
    }

    public async function testValuesAreStoredByReferenceIfSerializationIsDisabled(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $object = new CacheArrayStoreTestObject();
        $object->foo = true;

        await $store->put('object', $object, 10);
        $object->bar = true;

        $retrievedObject = await $store->get('object')
            as CacheArrayStoreTestObject;

        self::assertTrue($retrievedObject->foo);
        self::assertTrue($retrievedObject->bar);
    }

    public async function testReleasingLockAfterAlreadyForceReleasedByAnotherOwnerFails(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $owner = $store->lock('foo', 10);
        $wannabeOwner = $store->lock('foo', 10);
        await $owner->acquire();
        await $wannabeOwner->forceRelease();

        self::assertFalse(await $wannabeOwner->release());
    }

    public async function testOwnerStatusCanBeCheckedAfterRestoringLock(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $firstLock = $store->lock('foo', 10);

        self::assertTrue(await $firstLock->acquire());
        $owner = $firstLock->owner();

        $secondLock = $store->restoreLock('foo', $owner);
        self::assertTrue(await $secondLock->isOwnedByCurrentProcess());
    }

    public async function testOtherOwnerDoesNotOwnLockAfterRestore(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $firstLock = $store->lock('foo', 10);

        self::assertTrue(await $firstLock->acquire());

        $secondLock = $store->restoreLock('foo', 'other_owner');

        self::assertFalse(await $secondLock->isOwnedByCurrentProcess());
    }

    public async function testExpiredLockCannotBeRefreshedByPreviousOwner(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new ArrayStore(false, $clock);
        $lock = $store->lock('foo', 10);
        self::assertTrue(await $lock->acquire());

        $clock->advance(11);

        self::assertFalse(await $lock->refresh(20));
    }

    public async function testRestoringNonExistingLockDoesNotOwnAnything(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $firstLock = $store->restoreLock('foo', 'owner');

        self::assertFalse(await $firstLock->isOwnedByCurrentProcess());
    }

    public async function testCanGetAll(): Awaitable<void> {
        $now = \time();
        $store = new ArrayStore(false, new Clock('UTC', $now));
        await $store->put('foo', 'bar', 10);

        self::assertEquals(
            dict[
                'foo' =>
                    shape('value' => 'bar', 'expiresAt' => (float)($now + 10)),
            ],
            $store->all(),
        );
    }

    public async function testCanGetAllWhenSerialized(): Awaitable<void> {
        $now = \time();
        $store = new ArrayStore(true, new Clock('UTC', $now));
        await $store->put('foo', 'bar', 10);
        $expiresAt = (float)($now + 10);
        self::assertEquals(
            dict['foo' => shape('value' => 'bar', 'expiresAt' => $expiresAt)],
            $store->all(),
        );

        // Now let's put a serializable value in there
        await $store->forget('foo');
        $value = new CacheArrayStoreTestObject();
        $value->foo = true;
        await $store->put('foo', $value, 10);

        self::assertEquals(
            dict['foo' => shape('value' => $value, 'expiresAt' => $expiresAt)],
            $store->all(),
        );

        self::assertEquals(
            \serialize($value),
            ($store->all(false)['foo'] ?? null)['value'] ?? null,
        );
    }
}

final class CacheArrayStoreTestObject {
    public bool $foo = false;
    public bool $bar = false;
}

<<__EntryPoint>>
async function laravel_cache_cache_array_store_test(): Awaitable<void> {
    await (new CacheArrayStoreTest())->run();
}
