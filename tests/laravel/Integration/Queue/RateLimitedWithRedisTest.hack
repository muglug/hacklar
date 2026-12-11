namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\RateLimiter;
use type Illuminate\Cache\RateLimiting\Limit;
use type Illuminate\Container\Container;
use type Illuminate\Queue\Jobs\{FakeJob, Job};
use type Illuminate\Queue\Middleware\RateLimitedWithRedis;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Integration/Queue/RateLimitedWithRedisTest.php.
 *
 * As RateLimitedTest.hack: the middleware runs around a recording handler
 * (QueueMiddlewareFixture) over a FakeJob, here with the container's
 * RedisManager on the test Redis server, as
 * ThrottlesExceptionsWithRedisTest.hack sets it up. The cases run with
 * TEST_LARAVEL_REDIS=1 (make test-redis); otherwise they are skipped. Each
 * case names its limiter with a random suffix, as Laravel's test jobs use
 * Str::random(). The conditional case keys on the job's name where Laravel
 * calls isAdmin() on the job object, and a job that is neither run nor
 * released is the skipped one.
 *
 * Left out: testMiddlewareSerialization (middleware objects are built when
 * the job is registered, not serialized with the job; the queued settings
 * round trip is RateLimitedWithRedis::toQueuePayload()).
 */
final class RateLimitedWithRedisTest extends TestCase {
    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        await parent::runTest($test);
    }

    private static function limiter(): RateLimiter {
        $limiter = QueueMiddlewareFixture::container();
        Container::getInstance()
            ->instance<RedisManager>(new RedisManager(\App\redis()));
        return $limiter;
    }

    private static function key(): string {
        return 'rate-limited-'.\bin2hex(\random_bytes(5));
    }

    public async function testUnlimitedJobsAreExecuted(): Awaitable<void> {
        $key = self::key();
        self::limiter()->for($key, (mixed ...$_args) ==> Limit::none());

        await self::assertJobRanSuccessfully(new RateLimitedWithRedis($key));
        await self::assertJobRanSuccessfully(new RateLimitedWithRedis($key));
    }

    public async function testRateLimitedJobsAreNotExecutedOnLimitReached(
    ): Awaitable<void> {
        $key = self::key();
        self::limiter()->for($key, (mixed ...$_args) ==> Limit::perMinute(1));

        await self::assertJobRanSuccessfully(new RateLimitedWithRedis($key));
        await self::assertJobWasReleased(new RateLimitedWithRedis($key));
    }

    public async function testRateLimitedJobsCanBeSkippedOnLimitReached(
    ): Awaitable<void> {
        $key = self::key();
        self::limiter()->for($key, (mixed ...$_args) ==> Limit::perMinute(1));

        await self::assertJobRanSuccessfully(
            (new RateLimitedWithRedis($key))->dontRelease(),
        );
        await self::assertJobWasSkipped(
            (new RateLimitedWithRedis($key))->dontRelease(),
        );
    }

    public async function testJobsCanHaveConditionalRateLimits(
    ): Awaitable<void> {
        $limiter = self::limiter();
        $conditional = (mixed ...$args) ==>
            ($args[0] as Job)->getName() === 'admin'
                ? Limit::none()
                : Limit::perMinute(1);

        $adminKey = self::key();
        $limiter->for($adminKey, $conditional);
        await self::assertJobRanSuccessfully(
            new RateLimitedWithRedis($adminKey),
            'admin',
        );
        await self::assertJobRanSuccessfully(
            new RateLimitedWithRedis($adminKey),
            'admin',
        );

        $nonAdminKey = self::key();
        $limiter->for($nonAdminKey, $conditional);
        await self::assertJobRanSuccessfully(
            new RateLimitedWithRedis($nonAdminKey),
        );
        await self::assertJobWasReleased(
            new RateLimitedWithRedis($nonAdminKey),
        );
    }

    public async function testLimitsAreNotHitWhenAnotherLimitIsReached(
    ): Awaitable<void> {
        $key = self::key();
        self::limiter()->for(
            $key,
            (mixed ...$_args) ==> vec[
                Limit::perHour(10)->by('global'),
                Limit::perHour(1)->by('tenant'),
            ],
        );

        await self::assertJobRanSuccessfully(new RateLimitedWithRedis($key));
        await self::assertJobWasReleased(new RateLimitedWithRedis($key));
        await self::assertJobWasReleased(new RateLimitedWithRedis($key));

        await self::assertHitCount($key.'global', 1);
        await self::assertHitCount($key.'tenant', 1);
    }

    public async function testLimitsAreNotHitWhenAnotherLimitIsReachedAndJobIsSkipped(
    ): Awaitable<void> {
        $key = self::key();
        self::limiter()->for(
            $key,
            (mixed ...$_args) ==> vec[
                Limit::perHour(10)->by('global'),
                Limit::perHour(1)->by('tenant'),
            ],
        );

        await self::assertJobRanSuccessfully(
            (new RateLimitedWithRedis($key))->dontRelease(),
        );
        await self::assertJobWasSkipped(
            (new RateLimitedWithRedis($key))->dontRelease(),
        );
        await self::assertJobWasSkipped(
            (new RateLimitedWithRedis($key))->dontRelease(),
        );

        await self::assertHitCount($key.'global', 1);
        await self::assertHitCount($key.'tenant', 1);
    }

    // The duration limiter's hit count, as Laravel reads it with hget();
    // the limiter keeps it under the connection's duration-limiter key.
    private static async function assertHitCount(
        string $key,
        int $expected,
    ): Awaitable<void> {
        $redis = Container::getInstance()->get<RedisManager>()->connection();
        $count = await $redis->command(
            vec[
                'HGET',
                $redis->key('duration-limiter', \hash('md5', $key) as string),
                'count',
            ],
        );
        self::assertSame($expected, (int)($count as arraykey));
    }

    private static async function assertJobRanSuccessfully(
        RateLimitedWithRedis $middleware,
        string $name = 'job',
    ): Awaitable<void> {
        $job = new FakeJob();
        $job->name = $name;
        self::assertTrue(
            await QueueMiddlewareFixture::call($job, vec[$middleware]),
        );
        self::assertFalse($job->isReleased());
    }

    private static async function assertJobWasReleased(
        RateLimitedWithRedis $middleware,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertFalse(
            await QueueMiddlewareFixture::call($job, vec[$middleware]),
        );
        self::assertTrue($job->isReleased());
    }

    private static async function assertJobWasSkipped(
        RateLimitedWithRedis $middleware,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertFalse(
            await QueueMiddlewareFixture::call($job, vec[$middleware]),
        );
        self::assertFalse($job->isReleased());
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_rate_limited_with_redis_test(
): Awaitable<void> {
    await (new RateLimitedWithRedisTest())->run();
}
