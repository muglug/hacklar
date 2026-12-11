namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{RateLimiter, RedisStore, Repository};
use type Illuminate\Redis\Connections\Connection;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Integration/Cache/RedisCacheIntegrationTest.php.
 *
 * Laravel runs each case over the phpredis and Predis drivers; the port
 * has one native Redis client, so each case runs once against the
 * configured server (TEST_LARAVEL_REDIS=1, as make test-redis sets),
 * under a random store prefix. ttl('k') is the TTL command on the
 * prefixed key.
 */
final class RedisCacheIntegrationTest extends TestCase {
    private string $prefix = '';

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        $this->prefix =
            'cache-integration-test-'.\bin2hex(\random_bytes(8)).':';
        await parent::runTest($test);
    }

    private function redis(): Connection {
        return \App\redis();
    }

    private function repository(): Repository {
        return new Repository(
            new RedisStore(new RedisManager($this->redis()), $this->prefix),
        );
    }

    private async function ttl(string $key): Awaitable<int> {
        $redis = $this->redis();
        return await $redis->command(
            vec['TTL', $redis->prefixed($this->prefix.$key)],
        ) as int;
    }

    public async function testRedisCacheAddTwice(): Awaitable<void> {
        $repository = $this->repository();
        self::assertTrue(await $repository->add('k', 'v', 3600));
        self::assertFalse(await $repository->add('k', 'v', 3600));
        self::assertGreaterThan(3500, await $this->ttl('k'));
    }

    public async function testRedisCacheRateLimiter(): Awaitable<void> {
        $rateLimiter = new RateLimiter($this->repository());
        self::assertFalse(await $rateLimiter->tooManyAttempts('key', 1));
        self::assertEquals(1, await $rateLimiter->hit('key', 60));
        self::assertTrue(await $rateLimiter->tooManyAttempts('key', 1));
        self::assertFalse(await $rateLimiter->tooManyAttempts('key', 2));
    }

    public async function testRedisCacheAddFalse(): Awaitable<void> {
        $repository = $this->repository();
        await $repository->forever('k', false);
        self::assertFalse(await $repository->add('k', 'v', 60));
        self::assertEquals(-1, await $this->ttl('k'));
    }

    public async function testRedisCacheAddNull(): Awaitable<void> {
        $repository = $this->repository();
        await $repository->forever('k', null);
        self::assertFalse(await $repository->add('k', 'v', 60));
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_redis_cache_integration_test(
): Awaitable<void> {
    await (new RedisCacheIntegrationTest())->run();
}
