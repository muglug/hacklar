namespace Hacklar\Test\Laravel\Integration\Queue;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Queue\Jobs\FakeJob;
use type Illuminate\Queue\Middleware\ThrottlesExceptionsWithRedis;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework
 * tests/Integration/Queue/ThrottlesExceptionsWithRedisTest.php.
 *
 * As ThrottlesExceptionsTest.hack: the middleware runs around a recording
 * handler (QueueMiddlewareFixture) over a FakeJob, here with the
 * container's RedisManager on the test Redis server. Each case keys its
 * circuit with a random suffix where Laravel uses Str::random(). The
 * cases run with TEST_LARAVEL_REDIS=1 (make test-redis); otherwise they
 * are skipped. backoffUsing() takes the closure Laravel's backoff() takes,
 * and report() passes exceptions to the reporter set with reportUsing(),
 * which stands in for Exceptions::fake().
 */
final class ThrottlesExceptionsWithRedisTest extends TestCase {
    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        $container = new Container();
        Container::setInstance($container);
        $container->instance<RedisManager>(new RedisManager(\App\redis()));
        await parent::runTest($test);
    }

    public async function testCircuitIsOpenedForJobErrors(): Awaitable<void> {
        $key = self::key();
        await self::assertJobWasReleasedImmediately($key);
        await self::assertJobWasReleasedImmediately($key);
        await self::assertJobWasReleasedWithDelay($key);
    }

    public async function testCircuitStaysClosedForSuccessfulJobs(
    ): Awaitable<void> {
        $key = self::key();
        await self::assertJobRanSuccessfully($key);
        await self::assertJobRanSuccessfully($key);
        await self::assertJobRanSuccessfully($key);
    }

    public async function testCircuitResetsAfterSuccess(): Awaitable<void> {
        $key = self::key();
        await self::assertJobWasReleasedImmediately($key);
        await self::assertJobRanSuccessfully($key);
        await self::assertJobWasReleasedImmediately($key);
        await self::assertJobWasReleasedImmediately($key);
        await self::assertJobWasReleasedWithDelay($key);
    }

    public async function testReportingExceptions(): Awaitable<void> {
        $reported = new Ref<vec<\Throwable>>(vec[]);
        $middleware = (new ThrottlesExceptionsWithRedis())
            ->by(self::key())
            ->reportUsing($e ==> {
                $reported->value[] = $e;
            });
        $whoops = new \RuntimeException('Whoops!');

        $middleware->report();
        await QueueMiddlewareFixture::call(
            new FakeJob(),
            vec[$middleware],
            $whoops,
        );
        $middleware->report($_ ==> true);
        await QueueMiddlewareFixture::call(
            new FakeJob(),
            vec[$middleware],
            $whoops,
        );
        $middleware->report($_ ==> false);
        await QueueMiddlewareFixture::call(
            new FakeJob(),
            vec[$middleware],
            $whoops,
        );

        self::assertCount(2, $reported->value);
        self::assertSame($whoops, $reported->value[0]);
    }

    public async function testItCanBackoffUsingException(): Awaitable<void> {
        $expectedException = new \RuntimeException('Whoops!');
        $receivedException = new Ref<?\Throwable>(null);
        $middleware = (new ThrottlesExceptionsWithRedis())
            ->by(self::key())
            ->backoffUsing($throwable ==> {
                $receivedException->value = $throwable;
                return 5;
            });

        $job = new FakeJob();
        await QueueMiddlewareFixture::call(
            $job,
            vec[$middleware],
            $expectedException,
        );

        self::assertSame($expectedException, $receivedException->value);
        self::assertSame(300, $job->releaseDelay);
    }

    private static function key(): string {
        return 'throttles-redis-'.\bin2hex(\random_bytes(8));
    }

    private static function circuit(string $key): ThrottlesExceptionsWithRedis {
        return (new ThrottlesExceptionsWithRedis(2, 10 * 60))->by($key);
    }

    private static async function assertJobWasReleasedImmediately(
        string $key,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertTrue(await QueueMiddlewareFixture::call(
            $job,
            vec[self::circuit($key)],
            new \Exception(),
        ));
        self::assertTrue($job->isReleased());
        self::assertSame(0, $job->releaseDelay);
    }

    private static async function assertJobWasReleasedWithDelay(
        string $key,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertFalse(await QueueMiddlewareFixture::call(
            $job,
            vec[self::circuit($key)],
            new \Exception(),
        ));
        self::assertTrue($job->isReleased());
        $delay = $job->releaseDelay ?? 0;
        self::assertTrue($delay >= 590 && $delay <= 610);
    }

    private static async function assertJobRanSuccessfully(
        string $key,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertTrue(
            await QueueMiddlewareFixture::call($job, vec[self::circuit($key)]),
        );
        self::assertFalse($job->isReleased());
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_throttles_exceptions_with_redis_test(
): Awaitable<void> {
    await (new ThrottlesExceptionsWithRedisTest())->run();
}
