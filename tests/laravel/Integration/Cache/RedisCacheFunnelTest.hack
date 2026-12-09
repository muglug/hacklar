namespace Hacklar\Test\Laravel\Integration\Cache;

use type Illuminate\Cache\{RedisStore, Repository};
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Integration/Cache/RedisCacheFunnelTest.php.
 *
 * Cache::store('redis') is a Repository over a RedisStore on the configured
 * Redis server, under a random prefix so runs do not share locks. Run with
 * TEST_LARAVEL_REDIS=1 (make test-redis); otherwise the cases are skipped.
 */
final class RedisCacheFunnelTest extends CacheFunnelTestCase {
    private ?Repository $repository = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        await parent::runTest($test);
    }

    <<__Override>>
    protected function cache(): Repository {
        $this->repository ??= new Repository(new RedisStore(
            new RedisManager(\App\redis()),
            'cache-funnel-test-'.\bin2hex(\random_bytes(8)).':',
        ));
        return $this->repository;
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_redis_cache_funnel_test(
): Awaitable<void> {
    await (new RedisCacheFunnelTest())->run();
}
