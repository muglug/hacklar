namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Cache\{
    ArrayStore,
    FileStore,
    Lock,
    Repository,
    RepositoryEvent,
    TaggedCache,
    Ttl,
};
use type Illuminate\Contracts\Cache\{
    CanFlushLocks,
    LockProvider,
    LockTimeoutException,
    Store,
};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Filesystem\Filesystem;

/**
 * Port of laravel/framework tests/Cache/CacheRepositoryTest.php.
 *
 * The store doubles become CacheRepositoryTestStore, which answers get()
 * and many() from its $values and records every call for the test to
 * check, and CacheRepositoryTestAddingStore, the same with an atomic add,
 * lock flushing and locks (standing in for the RedisStore double). The
 * lock double is CacheRepositoryTestLock, which records the block()
 * arguments. Carbon::setTestNow becomes a frozen Hacklar\Clock passed to
 * the repository. Repository methods are async, so each call is awaited.
 * Hack keys are strings, so get() with an array of keys is many(), and
 * the integer keys of testGetReturnsMultipleValuesFromCacheWhenGivenAnArrayOfOneTwoThree
 * are numeric strings. The enum key is a Hack enum declared `as string`.
 *
 * Left out:
 * - The Closure default in testDefaultValueIsReturned and the Closure TTLs
 *   in testRememberMethodCallsPutAndReturnsDefault and
 *   testRememberWithWarmthCallsPutAndReturnsDefault: defaults are values
 *   and TTLs are Ttl values (the rest of those tests is kept).
 * - testSettingMultipleItemsInCacheIterator: setMultiple takes a dict.
 * - testRegisterMacroWithNonStaticCall: Macroable relies on __call, which
 *   Hack does not have.
 * - testGetReturnsIncompleteClassWhenNoHandlerRegistered,
 *   testGetCallsHandlerWithKeyAndClassForIncompleteClass and
 *   testManyCallsHandlerForEachIncompleteClass: HHVM has no
 *   __PHP_Incomplete_Class, so the handler is not ported.
 */
final class CacheRepositoryTest extends TestCase {
    // 2030-07-25 12:13:14 UTC
    const int TEST_TIME = 1911211994;

    public async function testGetReturnsValueFromCache(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 'bar';
        self::assertSame('bar', await $repo->get('foo'));
        self::assertSame(vec[tuple('get', vec['foo'])], $store->calls);
    }

    public async function testGetReturnsMultipleValuesFromCacheWhenGivenAnArray(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values = dict['foo' => 'bar', 'bar' => 'baz'];
        self::assertEquals(
            dict['foo' => 'bar', 'bar' => 'baz'],
            await $repo->many(vec['foo', 'bar']),
        );
        self::assertSame(
            vec[tuple('many', vec[vec['foo', 'bar']])],
            $store->calls,
        );
    }

    public async function testGetReturnsMultipleValuesFromCacheWhenGivenAnArrayWithDefaultValues(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values = dict['bar' => 'baz'];
        self::assertEquals(
            dict['foo' => 'default', 'bar' => 'baz'],
            await $repo->many(dict['foo' => 'default', 'bar' => null]),
        );
    }

    public async function testGetReturnsMultipleValuesFromCacheWhenGivenAnArrayOfOneTwoThree(
    ): Awaitable<void> {
        list($repo, $_store) = $this->getRepository();
        self::assertEquals(
            dict['1' => null, '2' => null, '3' => null],
            await $repo->many(vec['1', '2', '3']),
        );
    }

    public async function testDefaultValueIsReturned(): Awaitable<void> {
        list($repo, $_store) = $this->getRepository();
        self::assertSame('bar', await $repo->get('foo', 'bar'));
        self::assertSame('baz', await $repo->get('boom', 'baz'));
    }

    public function testSettingDefaultCacheTime(): void {
        list($repo, $_store) = $this->getRepository();
        $repo->setDefaultCacheTime(10);
        self::assertEquals(10, $repo->getDefaultCacheTime());
    }

    public async function testHasMethod(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values = dict['bar' => 'bar', 'baz' => false];

        self::assertTrue(await $repo->has('bar'));
        self::assertFalse(await $repo->has('foo'));
        self::assertTrue(await $repo->has('baz'));
    }

    public async function testMissingMethod(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values = dict['bar' => 'bar'];

        self::assertTrue(await $repo->missing('foo'));
        self::assertFalse(await $repo->missing('bar'));
    }

    public async function testRememberMethodCallsPutAndReturnsDefault(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $result = await $repo->remember('foo', 10, async () ==> 'bar');
        self::assertSame('bar', $result);
        self::assertSame(
            vec[tuple('put', vec['foo', 'bar', 10])],
            $store->writes(),
        );

        list($repo, $store) = $this->getRepository();
        $now = self::now();
        $result = await $repo->remember(
            'foo',
            $now->modify('+10 minutes +2 seconds'),
            async () ==> 'bar',
        );
        self::assertSame('bar', $result);
        $result = await $repo->remember(
            'baz',
            $now->modify('+10 minutes -2 seconds'),
            async () ==> 'qux',
        );
        self::assertSame('qux', $result);
        self::assertSame(
            vec[
                tuple('put', vec['foo', 'bar', 602]),
                tuple('put', vec['baz', 'qux', 598]),
            ],
            $store->writes(),
        );
    }

    public async function testRememberWithWarmthReturnsCachedValue(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 'bar';

        $result = await $repo->rememberWithWarmth(
            'foo',
            10,
            async () ==> self::fail('The cache callback should not be called.'),
        );

        self::assertSame(tuple('bar', true), $result);
        self::assertEmpty($store->writes());
    }

    public async function testRememberWithWarmthCallsPutAndReturnsDefault(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();

        $result =
            await $repo->rememberWithWarmth('foo', 10, async () ==> 'bar');

        self::assertSame(tuple('bar', false), $result);
        self::assertSame(
            vec[tuple('put', vec['foo', 'bar', 10])],
            $store->writes(),
        );
    }

    public async function testRememberForeverMethodCallsForeverAndReturnsDefault(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $result = await $repo->rememberForever('foo', async () ==> 'bar');
        self::assertSame('bar', $result);
        self::assertSame(
            vec[tuple('forever', vec['foo', 'bar'])],
            $store->writes(),
        );
    }

    public async function testPuttingMultipleItemsInCache(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        await $repo->putMany(dict['foo' => 'bar', 'bar' => 'baz'], 1);
        self::assertSame(
            vec[tuple('putMany', vec[dict['foo' => 'bar', 'bar' => 'baz'], 1])],
            $store->writes(),
        );
    }

    public async function testSettingMultipleItemsInCacheArray(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $result =
            await $repo->setMultiple(dict['foo' => 'bar', 'bar' => 'baz'], 1);
        self::assertTrue($result);
        self::assertSame(
            vec[tuple('putMany', vec[dict['foo' => 'bar', 'bar' => 'baz'], 1])],
            $store->writes(),
        );
    }

    public async function testPutWithNullTTLRemembersItemForever(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        self::assertTrue(await $repo->put('foo', 'bar'));
        self::assertSame(
            vec[tuple('forever', vec['foo', 'bar'])],
            $store->writes(),
        );
    }

    public async function testPutWithDatetimeInPastOrZeroSecondsRemovesOldItem(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $result =
            await $repo->put('foo', 'bar', self::now()->modify('-10 minutes'));
        self::assertTrue($result);
        $result = await $repo->put('foo', 'bar', self::now());
        self::assertTrue($result);
        self::assertSame(
            vec[tuple('forget', vec['foo']), tuple('forget', vec['foo'])],
            $store->writes(),
        );
    }

    public async function testPutManyWithNullTTLRemembersItemsForever(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        self::assertTrue(
            await $repo->putMany(dict['foo' => 'bar', 'bar' => 'baz']),
        );
        self::assertSame(
            vec[
                tuple('forever', vec['foo', 'bar']),
                tuple('forever', vec['bar', 'baz']),
            ],
            $store->writes(),
        );
    }

    public async function testAddWithStoreFailureReturnsFalse(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->results['put'] = false;
        self::assertFalse(await $repo->add('foo', 'bar', 60));
    }

    public async function testCacheAddCallsRedisStoreAdd(): Awaitable<void> {
        $store = new CacheRepositoryTestAddingStore();
        $repository = new Repository($store);
        self::assertTrue(await $repository->add('k', 'v', 60));
        self::assertSame(vec[tuple('add', vec['k', 'v', 60])], $store->calls);
    }

    public async function testAddMethodCanAcceptDateIntervals(
    ): Awaitable<void> {
        $storeWithAdd = new CacheRepositoryTestAddingStore();
        $repository = new Repository($storeWithAdd);
        self::assertTrue(
            await $repository->add('k', 'v', new \DateInterval('PT61S')),
        );
        self::assertSame(
            vec[tuple('add', vec['k', 'v', 61])],
            $storeWithAdd->calls,
        );

        $storeWithoutAdd = new CacheRepositoryTestStore();
        $repository = new Repository($storeWithoutAdd);
        self::assertTrue(
            await $repository->add('k', 'v', new \DateInterval('PT60S')),
        );
        self::assertSame(
            vec[tuple('get', vec['k']), tuple('put', vec['k', 'v', 60])],
            $storeWithoutAdd->calls,
        );
    }

    public async function testAddMethodCanAcceptDateTimeInterface(
    ): Awaitable<void> {
        $clock = new Clock('UTC', self::TEST_TIME);
        $withAddStore = new CacheRepositoryTestAddingStore();
        $repository = new Repository($withAddStore, shape(), $clock);
        self::assertTrue(
            await $repository->add(
                'k',
                'v',
                self::now()->modify('+61 seconds'),
            ),
        );
        self::assertSame(
            vec[tuple('add', vec['k', 'v', 61])],
            $withAddStore->calls,
        );

        $noAddStore = new CacheRepositoryTestStore();
        $repository = new Repository($noAddStore, shape(), $clock);
        self::assertTrue(
            await $repository->add(
                'k',
                'v',
                self::now()->modify('+62 seconds'),
            ),
        );
        self::assertSame(
            vec[tuple('get', vec['k']), tuple('put', vec['k', 'v', 62])],
            $noAddStore->calls,
        );
    }

    public async function testAddWithNullTTLRemembersItemForever(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        self::assertTrue(await $repo->add('foo', 'bar'));
        self::assertSame(
            vec[tuple('get', vec['foo']), tuple('forever', vec['foo', 'bar'])],
            $store->calls,
        );
    }

    public async function testAddWithDatetimeInPastOrZeroSecondsReturnsImmediately(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $result =
            await $repo->add('foo', 'bar', self::now()->modify('-10 minutes'));
        self::assertFalse($result);
        $result = await $repo->add('foo', 'bar', self::now());
        self::assertFalse($result);
        $result = await $repo->add('foo', 'bar', -1);
        self::assertFalse($result);
        self::assertEmpty($store->calls);
    }

    public function dataProviderTestGetSeconds(): vec<vec<Ttl>> {
        $date = '2030-07-25 12:13:14 UTC';
        return vec[
            vec[self::now()->modify('+5 minutes')],
            vec[(new \DateTime($date))->modify('+5 minutes') as \DateTime],
            vec[(new \DateTimeImmutable($date))->modify('+5 minutes')],
            vec[new \DateInterval('PT5M')],
            vec[300],
        ];
    }

    <<DataProvider('dataProviderTestGetSeconds')>>
    public async function testGetSeconds(Ttl $duration): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        await $repo->put('foo', 'bar', $duration);
        self::assertSame(
            vec[tuple('put', vec['foo', 'bar', 300])],
            $store->writes(),
        );
    }

    public async function testForgettingCacheKey(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        await $repo->forget('a-key');
        self::assertSame(vec[tuple('forget', vec['a-key'])], $store->calls);
    }

    public async function testRemovingCacheKey(): Awaitable<void> {
        // Alias of Forget
        list($repo, $store) = $this->getRepository();
        await $repo->delete('a-key');
        self::assertSame(vec[tuple('forget', vec['a-key'])], $store->calls);
    }

    public async function testSettingCache(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $result = await $repo->set('foo', 'bar', 1);
        self::assertTrue($result);
        self::assertSame(
            vec[tuple('put', vec['foo', 'bar', 1])],
            $store->calls,
        );
    }

    public async function testClearingWholeCache(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        await $repo->clear();
        self::assertSame(vec[tuple('flush', vec[])], $store->calls);
    }

    public async function testGettingMultipleValuesFromCache(
    ): Awaitable<void> {
        $keys = vec['key1', 'key2', 'key3'];
        $default = 5;

        list($repo, $store) = $this->getRepository();
        $store->values = dict['key1' => 1];
        self::assertEquals(
            dict['key1' => 1, 'key2' => 5, 'key3' => 5],
            await $repo->getMultiple($keys, $default),
        );
        self::assertSame(
            vec[tuple('many', vec[vec['key1', 'key2', 'key3']])],
            $store->calls,
        );
    }

    public async function testRemovingMultipleKeys(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();

        self::assertTrue(
            await $repo->deleteMultiple(vec['a-key', 'a-second-key']),
        );
        self::assertSame(
            vec[
                tuple('forget', vec['a-key']),
                tuple('forget', vec['a-second-key']),
            ],
            $store->calls,
        );
    }

    public async function testRemovingMultipleKeysFailsIfOneFails(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->forgetResults['a-second-key'] = false;

        self::assertFalse(
            await $repo->deleteMultiple(vec['a-key', 'a-second-key']),
        );
    }

    public function testAllTagsArePassedToTaggableStore(): void {
        $repo = new Repository(new ArrayStore());

        $tagged = $repo->tags('foo', 'bar', 'baz');
        self::assertSame(
            vec['foo', 'bar', 'baz'],
            $tagged->getTags()->getNames(),
        );
    }

    public function testItThrowsExceptionWhenStoreDoesNotSupportTags(): void {
        $store = new FileStore(new Filesystem(), '/usr');
        self::assertThrows(
            \BadMethodCallException::class,
            () ==> (new Repository($store))->tags('foo'),
        );
    }

    public function testTagMethodReturnsTaggedCache(): void {
        $store = (new Repository(new ArrayStore()))->tags('foo');

        self::assertInstanceOf(TaggedCache::class, $store);
    }

    public function testPossibleInputTypesToTags(): void {
        $repo = new Repository(new ArrayStore());

        $store = $repo->tags('foo');
        self::assertEquals(vec['foo'], $store->getTags()->getNames());

        $store = $repo->tags(vec['foo!', 'Kangaroo']);
        self::assertEquals(
            vec['foo!', 'Kangaroo'],
            $store->getTags()->getNames(),
        );

        $store = $repo->tags('r1', 'r2', 'r3');
        self::assertEquals(
            vec['r1', 'r2', 'r3'],
            $store->getTags()->getNames(),
        );
    }

    public function testEventDispatcherIsPassedToStoreFromRepository(): void {
        $repo = new Repository(new ArrayStore());
        $repo->setEventDispatcher(new Dispatcher<RepositoryEvent>());

        $store = $repo->tags('foo');

        self::assertSame(
            $store->getEventDispatcher(),
            $repo->getEventDispatcher(),
        );
    }

    public function testDefaultCacheLifeTimeIsSetOnTaggableStore(): void {
        $repo = new Repository(new ArrayStore());
        $repo->setDefaultCacheTime(\random_int(1, 100));

        $store = $repo->tags('foo');

        self::assertSame(
            $store->getDefaultCacheTime(),
            $repo->getDefaultCacheTime(),
        );
    }

    public async function testFlushLocksDelegatesToStore(): Awaitable<void> {
        $flushable = new CacheRepositoryTestAddingStore();

        $repo = new Repository($flushable);

        self::assertTrue(await $repo->flushLocks());
        self::assertSame(vec[tuple('flushLocks', vec[])], $flushable->calls);
    }

    public function testTaggableRepositoriesSupportTags(): void {
        $taggableRepo = new Repository(new ArrayStore());

        self::assertTrue($taggableRepo->supportsTags());
    }

    public function testNonTaggableRepositoryDoesNotSupportTags(): void {
        $nonTaggable =
            new FileStore(new Filesystem(), \sys_get_temp_dir() as string);
        $nonTaggableRepo = new Repository($nonTaggable);

        self::assertFalse($nonTaggableRepo->supportsTags());
    }

    public function testFlushableLockRepositorySupportsFlushingLocks(): void {
        $flushableRepo = new Repository(new CacheRepositoryTestAddingStore());

        self::assertTrue($flushableRepo->supportsFlushingLocks());
    }

    public function testNonFlushableLockRepositoryDoesNotSupportFlushingLocks(
    ): void {
        $nonFlushableRepo = new Repository(new CacheRepositoryTestStore());

        self::assertFalse($nonFlushableRepo->supportsFlushingLocks());
    }

    public async function testItThrowsExceptionWhenStoreDoesNotSupportFlushingLocks(
    ): Awaitable<void> {
        $nonFlushableRepo = new Repository(new CacheRepositoryTestStore());

        await self::assertThrowsAsync(
            \BadMethodCallException::class,
            () ==> $nonFlushableRepo->flushLocks(),
        );
    }

    public async function testTouchWithSecondsTtlCorrectlyProxiesToStore(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        self::assertTrue(await $repo->touch('key', 60));
        self::assertSame(vec[tuple('touch', vec['key', 60])], $store->calls);
    }

    public async function testTouchWithDatetimeTtlCorrectlyProxiesToStore(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        self::assertTrue(
            await $repo->touch('key', self::now()->modify('+60 seconds')),
        );
        self::assertSame(vec[tuple('touch', vec['key', 60])], $store->calls);
    }

    public async function testTouchWithDateIntervalTtlCorrectlyProxiesToStore(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        self::assertTrue(await $repo->touch('key', new \DateInterval('PT60S')));
        self::assertSame(vec[tuple('touch', vec['key', 60])], $store->calls);
    }

    public async function testTouchWithDatetimeInPastOrZeroSecondsRemovesOldItem(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();

        self::assertTrue(
            await $repo->touch('key', self::now()->modify('-1 minute')),
        );
        self::assertTrue(await $repo->touch('key', 0));
        self::assertSame(
            vec[tuple('forget', vec['key']), tuple('forget', vec['key'])],
            $store->calls,
        );
    }

    public async function testTouchWorksWithEnumKey(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        self::assertTrue(await $repo->touch(CacheRepositoryTestKey::FOO, 60));
        self::assertSame(vec[tuple('touch', vec['foo', 60])], $store->calls);
    }

    public async function testAtomicExecutesCallbackAndReturnsResult(
    ): Awaitable<void> {
        $repo = new Repository(new ArrayStore());

        $result = await $repo->withoutOverlapping('foo', async () ==> 'bar');

        self::assertSame('bar', $result);
    }

    public async function testAtomicPassesLockAndWaitSecondsToLock(
    ): Awaitable<void> {
        $store = new CacheRepositoryTestAddingStore();
        $repo = new Repository($store);

        $result =
            await $repo->withoutOverlapping('foo', async () ==> 'bar', 30, 15);

        self::assertSame('bar', $result);
        self::assertSame(
            vec[tuple('lock', vec['foo', 30, null])],
            $store->calls,
        );
        self::assertSame(vec[15], $store->lastLock?->blocks);
    }

    public async function testAtomicPassesOwnerToLock(): Awaitable<void> {
        $store = new CacheRepositoryTestAddingStore();
        $repo = new Repository($store);

        $result = await $repo->withoutOverlapping(
            'foo',
            async () ==> 'bar',
            10,
            10,
            'my-owner',
        );

        self::assertSame('bar', $result);
        self::assertSame(
            vec[tuple('lock', vec['foo', 10, 'my-owner'])],
            $store->calls,
        );
        self::assertSame(vec[10], $store->lastLock?->blocks);
    }

    public async function testAtomicThrowsOnLockTimeout(): Awaitable<void> {
        $repo = new Repository(new ArrayStore());

        await $repo->lock('foo', 10)->acquire();

        $called = new \HH\Lib\Ref(false);

        try {
            await $repo->withoutOverlapping(
                'foo',
                async () ==> {
                    $called->value = true;
                },
                10,
                0,
            );

            self::fail('Expected LockTimeoutException was not thrown.');
        } catch (LockTimeoutException $_) {
            self::assertFalse($called->value);
        }
    }

    public async function testTaggedCacheWorksWithEnumKey(): Awaitable<void> {
        $cache = (new Repository(new ArrayStore()))->tags('test-tag');

        await $cache->put(CacheRepositoryTestKey::FOO, 5);
        self::assertSame(
            6,
            await $cache->increment(CacheRepositoryTestKey::FOO),
        );
        self::assertSame(
            5,
            await $cache->decrement(CacheRepositoryTestKey::FOO),
        );
    }

    public async function testItGetsAsString(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 'bar';
        self::assertSame('bar', await $repo->string('foo'));
    }

    public async function testItGetsAsStringWithDefault(): Awaitable<void> {
        list($repo, $_store) = $this->getRepository();
        self::assertSame('default', await $repo->string('foo', 'default'));
    }

    public async function testItThrowsExceptionWhenGettingNonStringAsString(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 123;
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $repo->string('foo'),
            'Cache value for key [foo] must be a string, integer given.',
        );
    }

    public async function testItGetsAsInteger(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 123;
        self::assertSame(123, await $repo->integer('foo'));
    }

    public async function testItGetsAsIntegerWithDefault(): Awaitable<void> {
        list($repo, $_store) = $this->getRepository();
        self::assertSame(456, await $repo->integer('foo', 456));
    }

    public async function testItGetsAsIntegerFromNumericString(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = '123';
        self::assertSame(123, await $repo->integer('foo'));
    }

    public async function testItThrowsExceptionWhenGettingNonIntegerAsInteger(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 'bar';
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $repo->integer('foo'),
            'Cache value for key [foo] must be an integer, string given.',
        );
    }

    public async function testItThrowsExceptionWhenGettingFloatStringAsInteger(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = '1.5';
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $repo->integer('foo'),
            'Cache value for key [foo] must be an integer, string given.',
        );
    }

    public async function testItGetsAsFloat(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 1.5;
        self::assertSame(1.5, await $repo->float('foo'));
    }

    public async function testItGetsAsFloatWithDefault(): Awaitable<void> {
        list($repo, $_store) = $this->getRepository();
        self::assertSame(2.5, await $repo->float('foo', 2.5));
    }

    public async function testItGetsAsFloatFromNumericString(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = '1.5';
        self::assertSame(1.5, await $repo->float('foo'));
    }

    public async function testItThrowsExceptionWhenGettingNonFloatAsFloat(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 'bar';
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $repo->float('foo'),
            'Cache value for key [foo] must be a float, string given.',
        );
    }

    public async function testItGetsAsBoolean(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = true;
        self::assertTrue(await $repo->boolean('foo'));
    }

    public async function testItGetsAsBooleanWithDefault(): Awaitable<void> {
        list($repo, $_store) = $this->getRepository();
        self::assertFalse(await $repo->boolean('foo', false));
    }

    public async function testItThrowsExceptionWhenGettingNonBooleanAsBoolean(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 'bar';
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $repo->boolean('foo'),
            'Cache value for key [foo] must be a boolean, string given.',
        );
    }

    public async function testItGetsAsArray(): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = vec['bar', 'baz'];
        self::assertSame(
            dict[0 => 'bar', 1 => 'baz'],
            await $repo->array('foo'),
        );
    }

    public async function testItGetsAsArrayWithDefault(): Awaitable<void> {
        list($repo, $_store) = $this->getRepository();
        self::assertSame(
            dict[0 => 'default'],
            await $repo->array('foo', dict[0 => 'default']),
        );
    }

    public async function testItThrowsExceptionWhenGettingNonArrayAsArray(
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = 'bar';
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $repo->array('foo'),
            'Cache value for key [foo] must be an array, string given.',
        );
    }

    public function typedGetterTypeMismatchProvider(): vec<vec<mixed>> {
        return vec[
            vec[
                'string',
                123,
                'Cache value for key [foo] must be a string, integer given.',
            ],
            vec[
                'integer',
                'bar',
                'Cache value for key [foo] must be an integer, string given.',
            ],
            vec[
                'float',
                'bar',
                'Cache value for key [foo] must be a float, string given.',
            ],
            vec[
                'boolean',
                'bar',
                'Cache value for key [foo] must be a boolean, string given.',
            ],
            vec[
                'array',
                'bar',
                'Cache value for key [foo] must be an array, string given.',
            ],
        ];
    }

    <<DataProvider('typedGetterTypeMismatchProvider')>>
    public async function testTypedGettersReportTypeMismatchesForEnumKeys(
        string $method,
        mixed $value,
        string $message,
    ): Awaitable<void> {
        list($repo, $store) = $this->getRepository();
        $store->values['foo'] = $value;
        $key = CacheRepositoryTestKey::FOO;
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            async () ==> {
                switch ($method) {
                    case 'string':
                        return await $repo->string($key);
                    case 'integer':
                        return await $repo->integer($key);
                    case 'float':
                        return await $repo->float($key);
                    case 'boolean':
                        return await $repo->boolean($key);
                    default:
                        return await $repo->array($key);
                }
            },
            $message,
        );
    }

    private function getRepository(): (Repository, CacheRepositoryTestStore) {
        $store = new CacheRepositoryTestStore();
        $repository =
            new Repository($store, shape(), new Clock('UTC', self::TEST_TIME));
        $repository->setEventDispatcher(new Dispatcher<RepositoryEvent>());
        return tuple($repository, $store);
    }

    private static function now(): \DateTimeImmutable {
        return new \DateTimeImmutable('@'.(string)self::TEST_TIME);
    }
}

enum CacheRepositoryTestKey: string as string {
    FOO = 'foo';
}

// The Store methods of the repository test's store doubles: get() and
// many() answer from $values, writes succeed unless $results (by method)
// or $forgetResults (by key) say otherwise, and every call is recorded.
trait CacheRepositoryTestRecordsCalls {
    require implements Store;

    public dict<string, mixed> $values = dict[];
    public dict<string, bool> $results = dict[];
    public dict<string, bool> $forgetResults = dict[];
    public vec<(string, vec<mixed>)> $calls = vec[];

    // The recorded calls other than reads.
    public function writes(): vec<(string, vec<mixed>)> {
        return \HH\Lib\Vec\filter(
            $this->calls,
            $call ==> $call[0] !== 'get' && $call[0] !== 'many',
        );
    }

    public async function get(string $key): Awaitable<mixed> {
        $this->calls[] = tuple('get', vec[$key]);
        return $this->values[$key] ?? null;
    }

    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        $this->calls[] = tuple('many', vec[$keys]);
        $result = dict[];
        foreach ($keys as $key) {
            $result[$key] = $this->values[$key] ?? null;
        }
        return $result;
    }

    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $this->calls[] = tuple('put', vec[$key, $value, $seconds]);
        return $this->results['put'] ?? true;
    }

    public async function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        $this->calls[] = tuple('putMany', vec[$values, $seconds]);
        return $this->results['putMany'] ?? true;
    }

    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $this->calls[] = tuple('increment', vec[$key, $value]);
        return false;
    }

    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $this->calls[] = tuple('decrement', vec[$key, $value]);
        return false;
    }

    public async function forever(string $key, mixed $value): Awaitable<bool> {
        $this->calls[] = tuple('forever', vec[$key, $value]);
        return $this->results['forever'] ?? true;
    }

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $this->calls[] = tuple('touch', vec[$key, $seconds]);
        return $this->results['touch'] ?? true;
    }

    public async function forget(string $key): Awaitable<bool> {
        $this->calls[] = tuple('forget', vec[$key]);
        return $this->forgetResults[$key] ?? true;
    }

    public async function flush(): Awaitable<bool> {
        $this->calls[] = tuple('flush', vec[]);
        return $this->results['flush'] ?? true;
    }

    public function getPrefix(): string {
        return '';
    }
}

// A store with only the Store contract.
final class CacheRepositoryTestStore implements Store {
    use CacheRepositoryTestRecordsCalls;
}

// A store with an atomic add, lock flushing and locks, like RedisStore.
final class CacheRepositoryTestAddingStore
    implements \HackCompat\Cache\AddsItems, CanFlushLocks, LockProvider {
    use CacheRepositoryTestRecordsCalls;

    public ?CacheRepositoryTestLock $lastLock = null;

    public async function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $this->calls[] = tuple('add', vec[$key, $value, $seconds]);
        return $this->results['add'] ?? true;
    }

    public async function flushLocks(): Awaitable<bool> {
        $this->calls[] = tuple('flushLocks', vec[]);
        return $this->results['flushLocks'] ?? true;
    }

    public function hasSeparateLockStore(): bool {
        return true;
    }

    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): Lock {
        $this->calls[] = tuple('lock', vec[$name, $seconds, $owner]);
        $lock = new CacheRepositoryTestLock($name, $seconds, $owner);
        $this->lastLock = $lock;
        return $lock;
    }

    public function restoreLock(string $name, string $owner): Lock {
        return $this->lock($name, 0, $owner);
    }
}

// A lock that records block() waits and runs the callback at once.
final class CacheRepositoryTestLock extends Lock {
    public vec<int> $blocks = vec[];

    public async function acquire(): Awaitable<bool> {
        return true;
    }

    public async function release(): Awaitable<bool> {
        return true;
    }

    public async function forceRelease(): Awaitable<void> {}

    protected async function getCurrentOwner(): Awaitable<?string> {
        return $this->owner;
    }

    <<__Override>>
    public async function block<T>(
        int $seconds,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $this->blocks[] = $seconds;
        return await $callback();
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_repository_test(): Awaitable<void> {
    await (new CacheRepositoryTest())->run();
}
