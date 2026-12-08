namespace Hacklar\Test\Laravel\Integration\Queue;

use type HH\Lib\Ref;
use type Hacklar\Clock;
use type Illuminate\Queue\Jobs\FakeJob;
use type Illuminate\Queue\Middleware\ThrottlesExceptions;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/ThrottlesExceptionsTest.php.
 *
 * The middleware runs around a recording handler that throws (see
 * QueueMiddlewareFixture) over a FakeJob, with a container whose
 * RateLimiter keeps its hits in an array store; a frozen Hacklar\Clock
 * stands in for Carbon's test time, in whole seconds. backoff() takes
 * minutes and backoffUsing() a closure, where Laravel's backoff() takes
 * either. report() passes exceptions to the reporter set with
 * reportUsing(), which stands in for Exceptions::fake(). The default key
 * hashes the job name with md5 where Laravel hashes the job class with
 * xxh128, which HHVM lacks.
 *
 * Left out:
 * - testItCanLimitPerSecond and testLimitingWithDefaultValues: they step
 *   Carbon's time in milliseconds; the clock here counts seconds.
 * - testUsesDisplayNameForCacheKeyWhenAvailable: a Hack job's name is its
 *   display name, which testUsesJobClassNameForCacheKey covers.
 */
final class ThrottlesExceptionsTest extends TestCase {
    public async function testCircuitIsOpenedForJobErrors(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        await self::assertJobWasReleasedImmediately(self::circuit());
        await self::assertJobWasReleasedImmediately(self::circuit());
        await self::assertJobWasReleasedWithDelay(self::circuit());
    }

    public async function testCircuitStaysClosedForSuccessfulJobs(
    ): Awaitable<void> {
        QueueMiddlewareFixture::container();
        await self::assertJobRanSuccessfully(self::circuit());
        await self::assertJobRanSuccessfully(self::circuit());
        await self::assertJobRanSuccessfully(self::circuit());
    }

    public async function testCircuitResetsAfterSuccess(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        await self::assertJobWasReleasedImmediately(self::circuit());
        await self::assertJobRanSuccessfully(self::circuit());
        await self::assertJobWasReleasedImmediately(self::circuit());
        await self::assertJobWasReleasedImmediately(self::circuit());
        await self::assertJobWasReleasedWithDelay(self::circuit());
    }

    public async function testCircuitCanSkipJob(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $job = new FakeJob();
        self::assertTrue(await QueueMiddlewareFixture::call(
            $job,
            vec[
                (new ThrottlesExceptions(2, 600))->deleteWhen(
                    \Exception::class,
                ),
            ],
            new \Exception(),
        ));
        self::assertTrue($job->isDeleted());
    }

    public async function testCircuitCanFailJob(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $job = new FakeJob();
        self::assertTrue(await QueueMiddlewareFixture::call(
            $job,
            vec[(new ThrottlesExceptions(2, 600))->failWhen(\Exception::class)],
            new \Exception(),
        ));
        self::assertTrue($job->hasFailed());
        self::assertFalse($job->isReleased());
    }

    public async function testItCanLimitPerMinute(): Awaitable<void> {
        $clock = new Clock('UTC', 946684800);
        QueueMiddlewareFixture::container($clock);
        $middleware = new ThrottlesExceptions(3, 60);
        $whoops = new \RuntimeException('Whoops!');

        for ($i = 0; $i < 3; $i++) {
            $job = new FakeJob();
            self::assertTrue(
                await QueueMiddlewareFixture::call(
                    $job,
                    vec[$middleware],
                    $whoops,
                ),
            );
            self::assertTrue($job->isReleased());
            $clock->advance(1);
        }

        $job = new FakeJob();
        self::assertFalse(
            await QueueMiddlewareFixture::call($job, vec[$middleware], $whoops),
        );
        self::assertTrue($job->isReleased());

        $clock->advance(56);
        $job = new FakeJob();
        self::assertFalse(
            await QueueMiddlewareFixture::call($job, vec[$middleware], $whoops),
        );
        self::assertTrue($job->isReleased());

        $clock->advance(1);
        $job = new FakeJob();
        self::assertTrue(
            await QueueMiddlewareFixture::call($job, vec[$middleware], $whoops),
        );
        self::assertTrue($job->isReleased());
    }

    public async function testItCanBackoffUsingException(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $expectedException = new \RuntimeException('Whoops!');
        $receivedException = new Ref<?\Throwable>(null);
        $middleware = (new ThrottlesExceptions())->backoffUsing($throwable ==> {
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

    public async function testReportingExceptions(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $reported = new Ref<vec<\Throwable>>(vec[]);
        $middleware = (new ThrottlesExceptions())->reportUsing(
            $e ==> {
                $reported->value[] = $e;
            },
        );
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

        self::assertContainsOnlyInstancesOf(
            \RuntimeException::class,
            $reported->value,
        );
        self::assertCount(2, $reported->value);
    }

    public async function testUsesJobClassNameForCacheKey(): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $job = new FakeJob();
        $job->name = 'App\\Jobs\\ThrottledJob';
        $expectedKey = 'laravel_throttles_exceptions:'.
            (\hash('md5', 'App\\Jobs\\ThrottledJob') as string);

        await QueueMiddlewareFixture::call(
            $job,
            vec[new ThrottlesExceptions()],
            new \RuntimeException('Whoops!'),
        );

        self::assertTrue($job->isReleased());
        self::assertSame(1, await $rateLimiter->attempts($expectedKey));
    }

    public async function testWhenRethrowsUnthrottledExceptions(
    ): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $middleware = (new ThrottlesExceptions())
            ->when($e ==> $e is \InvalidArgumentException)
            ->withPrefix('when:')
            ->backoff(1)
            ->byJob();

        $job = new FakeJob();
        await self::assertThrowsAsync(
            \LogicException::class,
            () ==> QueueMiddlewareFixture::call(
                $job,
                vec[$middleware],
                new \LogicException(),
            ),
        );
        self::assertFalse($job->isReleased());

        await QueueMiddlewareFixture::call(
            $job,
            vec[$middleware],
            new \InvalidArgumentException(),
        );
        self::assertSame(60, $job->releaseDelay);
    }

    private static function circuit(): ThrottlesExceptions {
        return (new ThrottlesExceptions(2, 10 * 60))->by('test');
    }

    private static async function assertJobWasReleasedImmediately(
        ThrottlesExceptions $middleware,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertTrue(await QueueMiddlewareFixture::call(
            $job,
            vec[$middleware],
            new \Exception(),
        ));
        self::assertTrue($job->isReleased());
        self::assertSame(0, $job->releaseDelay);
    }

    private static async function assertJobWasReleasedWithDelay(
        ThrottlesExceptions $middleware,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertFalse(await QueueMiddlewareFixture::call(
            $job,
            vec[$middleware],
            new \Exception(),
        ));
        self::assertTrue($job->isReleased());
        $delay = $job->releaseDelay ?? 0;
        self::assertTrue($delay >= 590 && $delay <= 610);
    }

    private static async function assertJobRanSuccessfully(
        ThrottlesExceptions $middleware,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertTrue(
            await QueueMiddlewareFixture::call($job, vec[$middleware]),
        );
        self::assertFalse($job->isReleased());
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_throttles_exceptions_test(
): Awaitable<void> {
    await (new ThrottlesExceptionsTest())->run();
}
