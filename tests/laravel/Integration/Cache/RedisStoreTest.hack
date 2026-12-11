namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{MemoizedStore, RedisStore, Repository};
use type Illuminate\Redis\Connections\Connection;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Integration/Cache/RedisStoreTest.php,
 * the cases on untagged values, bulk writes, connections and locks; the
 * tag cases are ported in tests/laravel/Cache/CacheRedisTaggedCacheTest:
 * testTagsCanBeAccessed, testTagEntriesCanBeStoredForever,
 * testTagEntriesCanBeIncremented, testIncrementedTagEntriesProperlyTurnStale,
 * testPastTtlTagEntriesAreNotAdded, testPutPastTtlTagEntriesProperlyTurnStale,
 * testTagsCanBeFlushedBySingleKey, testStaleEntriesCanBeFlushed,
 * testTouchedTagEntriesAreNotConsideredStale,
 * testTagsCanBeFlushedWithLargeNumberOfKeys and
 * testFlushStaleTagsRemovesExpiredEntriesAndStopsScanning.
 *
 * Cache::store('redis') is a Repository over a RedisStore on the configured
 * server (TEST_LARAVEL_REDIS=1, as make test-redis sets), under a random
 * prefix per case instead of clearing the database. Its connection is
 * 'cache' and its lock connection 'default', as Testbench configures the
 * redis store. ttl() and zcard() are the TTL and ZCARD commands on the
 * prefixed key. Laravel's recordCommands() helper listens for
 * CommandExecuted to check that bulk writes are pipelined; the native
 * client's pipelines dispatch no per-command events, so
 * testItStoresManyValuesForeverInOnePipeline and
 * testItDeletesManyValuesInOnePipeline check the values written and
 * deleted, and the transaction case checks INFO commandstats only.
 *
 * Left out:
 * - testCacheTtl's alignment to the half second: the port puts, reads at
 *   once, and reads again after 1.1 seconds.
 * - testPutManyCallsPutWhenClustered (a double of the cluster connection),
 *   testIncrementWithSerializationEnabled (skipped upstream),
 *   testFlushStaleTagsDoesNotDoublePrefixTheMatchPatternWithScanPrefix
 *   (phpredis' SCAN_PREFIX option).
 * - testFlushingManyTagsOnlyPassesEachEntrysOwnTagToTheScript and
 *   testFlushingTagsWhileASharedKeyIsRewrittenLeavesNoLiveValueUnindexed:
 *   they read the EVAL parameters from CommandExecuted events, which the
 *   native client's pipelined tag flush does not dispatch.
 * - testFlushLocksDoesNotAffectNonLockKeys: the cache and lock connections
 *   share the test database, so flushing locks flushes the values too.
 * - testTagEntriesCanBeDecrementedUsingEnumKeys: cache keys are strings.
 * - testRepositoriesThatOverrideForeverOrForgetStillSeeEachKey: Repository
 *   is sealed to the tagged caches, which keep their per-key forever().
 */
final class RedisStoreTest extends TestCase {
    private string $prefix = '';
    private ?Repository $repository = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        $this->prefix = 'redis-store-test-'.\bin2hex(\random_bytes(8)).':';
        $this->repository = null;
        await parent::runTest($test);
    }

    private function cache(): Repository {
        if ($this->repository is null) {
            $manager = new RedisManager(\App\redis());
            $manager->add('cache', \App\redis(null, 'cache'));
            $store = new RedisStore($manager, $this->prefix, 'cache');
            $store->setLockConnection('default');
            $this->repository = new Repository($store);
        }
        return $this->repository;
    }

    private function store(): RedisStore {
        return $this->cache()->getStore() as RedisStore;
    }

    private function connection(): Connection {
        return $this->store()->connection();
    }

    private async function ttl(string $key): Awaitable<int> {
        $connection = $this->connection();
        return await $connection->command(
            vec['TTL', $connection->prefixed($this->prefix.$key)],
        ) as int;
    }

    public async function testCacheTtl(): Awaitable<void> {
        $store = $this->cache();
        await $store->put('hello', 'world', 1);
        self::assertSame('world', await $store->get('hello'));
        await \HH\Asio\usleep(1100000);
        self::assertNull(await $store->get('hello'));
    }

    public async function testItCanStoreInfinite(): Awaitable<void> {
        $result = await $this->cache()->put('foo', \INF);
        self::assertTrue($result);
        self::assertSame(\INF, await $this->cache()->get('foo'));

        $result = await $this->cache()->put('bar', -\INF);
        self::assertTrue($result);
        self::assertSame(-\INF, await $this->cache()->get('bar'));
    }

    public async function testItCanStoreNan(): Awaitable<void> {
        $result = await $this->cache()->put('foo', \NAN);
        self::assertTrue($result);
        self::assertTrue(\is_nan(await $this->cache()->get('foo') as float));
    }

    public async function testItCanExpireWithZeroTTL(): Awaitable<void> {
        $result = await $this->cache()->put('foo', 10, 10);
        self::assertTrue($result);

        $result = await $this->cache()->put('foo', 10, 0);
        self::assertTrue($result);

        self::assertNull(await $this->cache()->get('foo'));
    }

    public async function testMultipleItemsCanBeSetAndRetrieved(
    ): Awaitable<void> {
        $store = $this->cache();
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
        self::assertSame(dict[], await $store->many(vec[]));
    }

    public async function testItStoresAndRetrievesValues(): Awaitable<void> {
        $store = $this->cache();
        self::assertNull(await $store->get('foo'));
        self::assertTrue(await $store->put('foo', 'bar', 60));
        self::assertTrue(await $store->put('number', 5, 60));
        self::assertTrue(await $store->put('float', 1.5, 60));

        self::assertSame('bar', await $store->get('foo'));
        self::assertEquals(5, await $store->get('number'));
        self::assertEquals(1.5, await $store->get('float'));
    }

    public async function testItStoresAndRetrievesManyValues(
    ): Awaitable<void> {
        $store = $this->cache();
        self::assertTrue(await $store->putMany(
            dict['foo' => 'bar', 'fizz' => 'buzz', 'norf' => 'quz'],
            60,
        ));
        self::assertSame(
            dict[
                'foo' => 'bar',
                'fizz' => 'buzz',
                'norf' => 'quz',
                'missing' => null,
            ],
            await $store->many(vec['foo', 'fizz', 'norf', 'missing']),
        );
    }

    public async function testItIncrementsAndDecrementsValues(
    ): Awaitable<void> {
        $store = $this->cache();
        await $store->put('count', 1, 60);
        self::assertSame(6, await $store->increment('count', 5));
        self::assertEquals(6, await $store->get('count'));
        self::assertSame(4, await $store->decrement('count', 2));
        self::assertEquals(4, await $store->get('count'));
    }

    public async function testItStoresValuesForeverAndCanTouchThem(
    ): Awaitable<void> {
        $store = $this->cache();
        self::assertTrue(await $store->forever('forever', 'value'));
        self::assertSame('value', await $store->get('forever'));
        self::assertSame(-1, await $this->ttl('forever'));

        await $store->put('touched', 'value', 10);
        self::assertTrue(await $store->touch('touched', 100));
        self::assertGreaterThan(10, await $this->ttl('touched'));
        self::assertSame('value', await $store->get('touched'));
    }

    public async function testItForgetsAndFlushesValues(): Awaitable<void> {
        $store = $this->cache();
        await $store->put('foo', 'bar', 60);
        await $store->put('fizz', 'buzz', 60);

        self::assertTrue(await $store->forget('foo'));
        self::assertNull(await $store->get('foo'));
        self::assertSame('buzz', await $store->get('fizz'));

        self::assertTrue(await $store->clear());
        self::assertNull(await $store->get('fizz'));
    }

    public async function testItStoresManyValuesForeverInOnePipeline(
    ): Awaitable<void> {
        $store = $this->cache();
        self::assertTrue(await $store->putMany(
            dict['foo' => 'bar', 'number' => 5, 'array' => dict['a' => 1]],
        ));
        self::assertEquals(
            dict['foo' => 'bar', 'number' => 5, 'array' => dict['a' => 1]],
            await $store->many(vec['foo', 'number', 'array']),
        );
        self::assertSame(-1, await $this->ttl('foo'));
        self::assertSame(6, await $store->increment('number'));
    }

    public async function testItStoresManyValuesWithTtlInOneTransactionPipeline(
    ): Awaitable<void> {
        $store = $this->cache();
        $connection = $this->connection();
        await $connection->command(vec['CONFIG', 'RESETSTAT']);

        self::assertTrue(
            await $store->putMany(dict['foo' => 'bar', 'fizz' => 'buzz'], 60),
        );

        $stats = await $connection->command(vec['INFO', 'commandstats'])
            as string;
        self::assertMatchesRegularExpression(
            '/cmdstat_multi:calls=1,/',
            $stats,
        );
        self::assertMatchesRegularExpression('/cmdstat_exec:calls=1,/', $stats);
        self::assertSame(
            dict['foo' => 'bar', 'fizz' => 'buzz'],
            await $store->many(vec['foo', 'fizz']),
        );
        $ttl = await $this->ttl('fizz');
        self::assertGreaterThan(0, $ttl);
        self::assertLessThanOrEqual(60, $ttl);
    }

    public async function testItDeletesManyValuesInOnePipeline(
    ): Awaitable<void> {
        $store = $this->cache();
        await $store->putMany(
            dict['foo' => 'bar', 'fizz' => 'buzz', 'norf' => 'quz'],
        );

        // The repeated key no longer exists when it is deleted the second time.
        self::assertFalse(
            await $store->deleteMultiple(vec['foo', 'fizz', 'foo']),
        );
        self::assertSame(
            dict['foo' => null, 'fizz' => null, 'norf' => 'quz'],
            await $store->many(vec['foo', 'fizz', 'norf']),
        );
        self::assertTrue(await $store->deleteMultiple(vec['norf']));
    }

    public async function testTaggedValuesStoredManyForeverCanBeFlushed(
    ): Awaitable<void> {
        $store = $this->cache();
        await $store->tags(vec['people'])
            ->putMany(dict['person-1' => 'Sally', 'person-2' => 'John']);
        self::assertSame(
            dict['person-1' => 'Sally', 'person-2' => 'John'],
            await $store->tags(vec['people'])
                ->many(vec['person-1', 'person-2']),
        );

        await $store->tags(vec['people'])->flush();

        self::assertSame(
            dict['person-1' => null, 'person-2' => null],
            await $store->tags(vec['people'])
                ->many(vec['person-1', 'person-2']),
        );
    }

    public async function testItWritesAndDeletesManyValuesAfterTheConnectionWasDropped(
    ): Awaitable<void> {
        $store = $this->cache();
        await $store->get('connect');
        $admin = \App\redis();
        $dropConnections = () ==> $admin->command(
            vec['CLIENT', 'KILL', 'TYPE', 'normal', 'SKIPME', 'yes'],
        );

        await $dropConnections();
        self::assertTrue(
            await $store->putMany(dict['foo' => 'bar', 'fizz' => 'buzz']),
        );
        await $dropConnections();
        self::assertTrue(
            await $store->putMany(dict['norf' => 'quz', 'baz' => 'qux'], 60),
        );
        await $dropConnections();
        self::assertTrue(await $store->deleteMultiple(vec['foo', 'norf']));

        self::assertSame(
            dict[
                'foo' => null,
                'fizz' => 'buzz',
                'norf' => null,
                'baz' => 'qux',
            ],
            await $store->many(vec['foo', 'fizz', 'norf', 'baz']),
        );
    }

    public async function testAFailedTransactionLeavesTheConnectionReadingItsOwnReplies(
    ): Awaitable<void> {
        $store = $this->cache();
        await $store->putMany(
            dict['first' => 'one', 'second' => 'two', 'third' => 'three'],
        );

        $admin = \App\redis();
        await $admin->command(vec['CONFIG', 'SET', 'maxmemory', '1']);
        try {
            await $store->putMany(dict['foo' => 'bar', 'fizz' => 'buzz'], 60);
            self::fail('Redis accepted writes over its memory limit.');
        } catch (\HackCompat\Testing\AssertionFailedError $e) {
            throw $e;
        } catch (\Exception $e) {
            self::assertStringContainsString('OOM', $e->getMessage());
        } finally {
            await $admin->command(vec['CONFIG', 'SET', 'maxmemory', '0']);
        }

        self::assertSame('one', await $store->get('first'));
        self::assertSame('two', await $store->get('second'));
        self::assertSame('three', await $store->get('third'));
    }

    public async function testDeletingManyMemoizedTaggedValuesDeletesThem(
    ): Awaitable<void> {
        $memoized = (
            new Repository(new MemoizedStore('redis', $this->cache()))
        )->tags(vec['people']);

        await $memoized->putMany(
            dict['person-1' => 'Sally', 'person-2' => 'John'],
            60,
        );
        self::assertSame('Sally', await $memoized->get('person-1'));

        self::assertTrue(
            await $memoized->deleteMultiple(vec['person-1', 'person-2']),
        );
        self::assertNull(await $memoized->get('person-1'));
        self::assertNull(
            await $this->cache()->tags(vec['people'])->get('person-1'),
        );
    }

    public async function testLocksCanBeFlushed(): Awaitable<void> {
        $store = $this->store();
        self::assertTrue($store->hasSeparateLockStore());

        await $store->lock('lock-1', 60)->acquire();
        await $store->lock('lock-2', 60)->acquire();
        await $store->lock('lock-3', 60)->acquire();

        self::assertTrue(await $store->flushLocks());

        self::assertTrue(await $store->lock('lock-1', 60)->acquire());
        self::assertTrue(await $store->lock('lock-2', 60)->acquire());
        self::assertTrue(await $store->lock('lock-3', 60)->acquire());
    }

    public function testHasSeparateLockStoreReturnsTrueWhenLockConnectionDiffers(
    ): void {
        self::assertTrue($this->store()->hasSeparateLockStore());
    }

    public function testHasSeparateLockStoreReturnsFalseWhenLockConnectionIsSame(
    ): void {
        $store = $this->store();
        $store->setConnection('default');
        $store->setLockConnection('default');

        self::assertFalse($store->hasSeparateLockStore());
    }

    public async function testFlushLocksThrowsExceptionWhenLockConnectionIsSame(
    ): Awaitable<void> {
        $store = $this->store();
        $store->setConnection('default');
        $store->setLockConnection('default');

        $thrown = null;
        try {
            await $store->flushLocks();
        } catch (\RuntimeException $e) {
            $thrown = $e;
        }
        self::assertNotNull($thrown);
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_redis_store_test(): Awaitable<void> {
    await (new RedisStoreTest())->run();
}
