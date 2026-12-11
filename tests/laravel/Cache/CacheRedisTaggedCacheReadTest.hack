namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\RedisStore;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Cache/CacheRedisTaggedCacheReadTest.php.
 *
 * Laravel mocks the Predis and phpredis clients to check that tagged
 * many() and flexible() read in one pipeline; the port's native client
 * has no client to mock, so the cases run against the configured server
 * (TEST_CACHE_REDIS=1, as make test-redis sets) under a random prefix and
 * check the values read. The tagged many() reads its keys with one MGET.
 *
 * Hack differences:
 * - many() defaults are values: a closure default is returned as is, as
 *   Hack cannot call a mixed value; the 'miss' default is the value the
 *   upstream closure returns.
 *
 * Left out:
 * - testManyUsesIndividualReadsWithPredisCluster and
 *   testManyRetriesPhpRedisReadsWhenThePipelineLosesItsConnection: they
 *   cover the Predis cluster and phpredis client classes, which the native
 *   client replaces.
 *
 * Left out by name:
 * - Ported without the pipeline spy as testManyReadsTaggedHitsAndMisses and
 *   testFlexibleReadsFreshTaggedValue:
 *   testManyReadsTaggedHitsAndMissesInOnePipeline,
 *   testFlexibleReadsFreshTaggedValueAndTimestampInOnePipeline.
 */
final class CacheRedisTaggedCacheReadTest extends TestCase {
    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_CACHE_REDIS', '') !== '1') return;
        await parent::runTest($test);
    }

    private static function store(): RedisStore {
        return new RedisStore(
            new RedisManager(\App\redis()),
            'tagged-read-test-'.\bin2hex(\random_bytes(8)).':',
        );
    }

    public async function testManyReadsTaggedHitsAndMisses(): Awaitable<void> {
        $cache = self::store()->tags(vec['store', 'facets']);
        await $cache->forever('hit', vec['facet']);

        self::assertEquals(
            dict['hit' => vec['facet'], '123' => null, 'miss' => 'fallback'],
            await $cache->many(
                dict['hit' => null, '123' => null, 'miss' => 'fallback'],
            ),
        );
    }

    public async function testFlexibleReadsFreshTaggedValue(): Awaitable<void> {
        $cache = self::store()->tags(vec['store']);
        await $cache->flexible('key', tuple(60, 120), async () ==> 'cached');

        self::assertSame(
            'cached',
            await $cache->flexible(
                'key',
                tuple(60, 120),
                async () ==> {
                    self::fail('The cached value is fresh.');
                },
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_redis_tagged_cache_read_test(
): Awaitable<void> {
    await (new CacheRedisTaggedCacheReadTest())->run();
}
