namespace Hacklar\Test\Laravel\Cache;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{RedisStore, RedisTaggedCache, RedisTagSet};
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Cache/CacheRedisTaggedCacheTest.php and
 * the tag cases of tests/Integration/Cache/RedisStoreTest.php.
 *
 * RedisStore and RedisTagSet are final typed classes, so the doubles of
 * CacheRedisTaggedCacheTest become a real server: a successful write must
 * leave the item key in the tag's sorted set, and a failed one must not.
 * Every case runs only when TEST_CACHE_REDIS=1 (make test-redis sets it).
 * Rather than clearing the database and counting KEYS *, each case uses
 * a random store prefix and counts the keys under it. Waiting for entries
 * to turn stale sleeps two seconds, as Laravel's tests do; Carbon's test
 * clock is not available to the store.
 * testTagsCanBeFlushedWithLargeNumberOfKeys writes 1500 keys rather than
 * 5000: enough to cross the 1000-key chunk.
 * Left out: testTagEntriesCanBeDecrementedUsingEnumKeys (keys are strings
 * here) and testFlushStaleTagsDoesNotDoublePrefixTheMatchPatternWithScanPrefix
 * (phpredis' SCAN_PREFIX option).
 */
final class CacheRedisTaggedCacheTest extends TestCase {
    public async function testTagEntriesAreRegisteredAfterSuccessfulWrites(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        $cache = $store->tags(vec['writes']);
        $writes = dict[
            'put' => async () ==> await $cache->put('put', 'value', 60),
            'forever' => async () ==> await $cache->forever('forever', 'value'),
            'add' => async () ==> await $cache->add('add', 'value', 60),
            'increment' => async () ==> await $cache->increment('increment', 2),
            'decrement' => async () ==> await $cache->decrement('decrement', 2),
        ];
        foreach ($writes as $key => $write) {
            self::assertTrue((await $write()) !== false);
            self::assertTrue(C\contains(
                await $this->entries($cache),
                await $cache->taggedItemKey($key),
            ));
        }
        // touch() re-registers the entry with its new expiry.
        self::assertTrue(await $cache->touch('put', 60));
        self::assertTrue(C\contains(
            await $this->entries($cache),
            await $cache->taggedItemKey('put'),
        ));
    }

    public async function testFailedWritesDoNotRegisterTagEntries(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        $cache = $store->tags(vec['writes']);
        self::assertTrue(await $cache->add('add', 'value', 60));
        $before = await $this->entries($cache);
        self::assertFalse(await $cache->add('add', 'other', 60));
        self::assertFalse(await $cache->touch('missing', 60));
        self::assertEquals($before, await $this->entries($cache));
    }

    public async function testTagsCanBeAccessed(): Awaitable<void> {
        foreach (vec['laravel_cache_', 'laravel-cache-'] as $cachePrefix) {
            $store = $this->liveStore($cachePrefix);
            if ($store is null) return;
            $tags = vec['people', 'author'];
            await $store->tags($tags)->put('name', 'Sally', 5);
            await $store->tags($tags)->put('age', 30, 5);
            self::assertSame('Sally', await $store->tags($tags)->get('name'));
            self::assertEquals('30', await $store->tags($tags)->get('age'));
            await $store->tags($tags)->flush();
            self::assertCount(0, await $this->keys($store));
        }
    }

    public async function testTagEntriesCanBeStoredForever(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        $tags = vec['people', 'author'];
        await $store->tags($tags)->forever('name', 'Sally');
        await $store->tags($tags)->forever('age', 30);
        self::assertSame('Sally', await $store->tags($tags)->get('name'));
        self::assertEquals('30', await $store->tags($tags)->get('age'));
        await $store->tags($tags)->flush();
        self::assertCount(0, await $this->keys($store));
    }

    public async function testTagEntriesCanBeIncremented(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['votes'])->put('person-1', 0, 5);
        await $store->tags(vec['votes'])->increment('person-1');
        await $store->tags(vec['votes'])->increment('person-1');
        self::assertEquals(
            '2',
            await $store->tags(vec['votes'])->get('person-1'),
        );
        await $store->tags(vec['votes'])->decrement('person-1');
        await $store->tags(vec['votes'])->decrement('person-1');
        self::assertEquals(
            '0',
            await $store->tags(vec['votes'])->get('person-1'),
        );
    }

    public async function testIncrementedTagEntriesProperlyTurnStale(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['votes'])->add('person-1', 0, 1);
        await $store->tags(vec['votes'])->increment('person-1');
        await $store->tags(vec['votes'])->increment('person-1');
        await \HH\Asio\usleep(2000000);
        await $store->tags(vec['votes'])->flushStale();
        self::assertCount(0, await $this->keys($store));
    }

    public async function testPastTtlTagEntriesAreNotAdded(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['votes'])
            ->add('person-1', 0, new \DateTime('yesterday'));
        self::assertNull(await $store->tags(vec['votes'])->get('person-1'));
        self::assertCount(0, await $this->keys($store));
    }

    public async function testPutPastTtlTagEntriesProperlyTurnStale(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['votes'])
            ->put('person-1', 0, new \DateTime('yesterday'));
        await $store->tags(vec['votes'])->flushStale();
        self::assertCount(0, await $this->keys($store));
    }

    public async function testTagsCanBeFlushedBySingleKey(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['people', 'author'])
            ->put('person-1', 'Sally', 5);
        await $store->tags(vec['people', 'artist'])->put('person-2', 'John', 5);
        await $store->tags(vec['artist'])->flush();
        self::assertSame(
            'Sally',
            await $store->tags(vec['people', 'author'])->get('person-1'),
        );
        self::assertNull(
            await $store->tags(vec['people', 'artist'])->get('person-2'),
        );
        // Sets for people, authors, and actual entry for Sally.
        self::assertCount(3, await $this->keys($store));
    }

    public async function testStaleEntriesCanBeFlushed(): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['people', 'author'])
            ->put('person-1', 'Sally', 1);
        await $store->tags(vec['people', 'artist'])->put('person-2', 'John', 1);
        await \HH\Asio\usleep(2000000);
        await $store->tags(vec['people', 'author'])
            ->put('person-3', 'Jennifer', 5);
        await $store->tags(vec['people'])->flushStale();
        // Sets for people, authors, and artists + individual entry for
        // Jennifer.
        self::assertCount(4, await $this->keys($store));
    }

    public async function testTouchedTagEntriesAreNotConsideredStale(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['people'])->put('person-1', 'Sally', 1);
        await $store->tags(vec['people'])->touch('person-1', 5);
        await \HH\Asio\usleep(2000000);
        await $store->tags(vec['people'])->flushStale();
        self::assertSame(
            'Sally',
            await $store->tags(vec['people'])->get('person-1'),
        );
        await $store->tags(vec['people'])->flush();
        self::assertNull(await $store->tags(vec['people'])->get('person-1'));
        self::assertCount(0, await $this->keys($store));
    }

    public async function testTagsCanBeFlushedWithLargeNumberOfKeys(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        $tags = vec['large-test-'.(string)\time()];
        for ($i = 1; $i <= 1500; $i++) {
            await $store->tags($tags)
                ->put('key:'.(string)$i, 'value:'.(string)$i, 300);
        }
        self::assertSame('value:1', await $store->tags($tags)->get('key:1'));
        self::assertSame(
            'value:1500',
            await $store->tags($tags)->get('key:1500'),
        );
        await $store->tags($tags)->flush();
        self::assertNull(await $store->tags($tags)->get('key:1'));
        self::assertNull(await $store->tags($tags)->get('key:1500'));
        self::assertCount(0, await $this->keys($store));
    }

    public async function testFlushStaleTagsRemovesExpiredEntriesAndStopsScanning(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['foo'])->put('expired', 'value', 1);
        await $store->tags(vec['foo'])->put('fresh', 'value', 3600);
        $connection = $store->connection();
        $tagSet = $connection->prefixed($store->getPrefix().'tag:foo:entries');
        self::assertSame(2, await $connection->command(vec['ZCARD', $tagSet]));
        await \HH\Asio\usleep(2000000);
        await $store->flushStaleTags();
        self::assertSame(1, await $connection->command(vec['ZCARD', $tagSet]));
        self::assertSame('value', await $store->tags(vec['foo'])->get('fresh'));
    }

    // Hack addition: a failover store flushes the stale tags of its first
    // Redis backing store.
    public async function testFailoverStoreFlushesStaleTagsOfItsRedisStore(
    ): Awaitable<void> {
        $store = $this->liveStore();
        if ($store is null) return;
        await $store->tags(vec['foo'])->put('expired', 'value', 1);
        await $store->tags(vec['foo'])->put('fresh', 'value', 3600);
        $connection = $store->connection();
        $tagSet = $connection->prefixed($store->getPrefix().'tag:foo:entries');
        $manager = new \Illuminate\Cache\CacheManager(
            new \Illuminate\Container\Container(),
            shape(
                'default' => 'array',
                'stores' => dict[
                    'array' => shape('driver' => 'array'),
                    'live' => shape('driver' => 'live'),
                ],
            ),
        );
        $manager->extend(
            'live',
            ($_container, $_config) ==>
                new \Illuminate\Cache\Repository($store),
        );
        $failover = new \Illuminate\Cache\FailoverStore(
            $manager,
            null,
            vec['array', 'live'],
        );
        await \HH\Asio\usleep(2000000);
        await $failover->flushStaleTags();
        self::assertSame(1, await $connection->command(vec['ZCARD', $tagSet]));
    }

    private async function entries(
        RedisTaggedCache $cache,
    ): Awaitable<vec<string>> {
        return await ($cache->getTags() as RedisTagSet)->entries();
    }

    private async function keys(RedisStore $store): Awaitable<vec<string>> {
        $connection = $store->connection();
        $keys = await $connection->request(
            vec['KEYS', $connection->prefixed($store->getPrefix()).'*'],
        );
        invariant($keys is vec<_>, 'Unexpected KEYS reply');
        return \HH\Lib\Vec\map($keys, $key ==> (string)$key);
    }

    // A store on the configured server under a random prefix, or null when
    // the Redis cases are not enabled.
    private function liveStore(string $prefix = 'laravel_cache_'): ?RedisStore {
        if (\App\setting('TEST_CACHE_REDIS', '') !== '1') return null;
        return new RedisStore(
            new RedisManager(\App\redis()),
            $prefix.\bin2hex(\random_bytes(8)).':',
        );
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_redis_tagged_cache_test(): Awaitable<void> {
    await (new CacheRedisTaggedCacheTest())->run();
}
