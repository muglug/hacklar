namespace Hacklar\Test\Laravel\Integration\Queue;

use type Illuminate\Cache\RateLimiting\Limit;
use type Illuminate\Queue\Jobs\{FakeJob, Job};
use type Illuminate\Queue\Middleware\RateLimited;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/RateLimitedTest.php.
 *
 * The middleware runs around a recording handler (see
 * QueueMiddlewareFixture) over a FakeJob, with a container whose
 * RateLimiter keeps its hits in an array store. The limiter callback
 * receives the queue job; the conditional case keys on the job's name
 * where Laravel calls a method on the job object. A job that is neither
 * run nor released is deleted by the queue's settlement, so "skipped"
 * checks it was not released. testItCanLimitPerMinute/PerSecond use a
 * frozen clock for Carbon's test time, starting on a minute boundary.
 *
 * Left out:
 * - testUnlimitedJobsAreExecutedUsingBackedEnum and
 *   testUnlimitedJobsAreExecutedUsingUnitEnum: the limiter name is a
 *   string; a Hack `as string` enum is its value.
 * - testRateLimitedJobsAreNotExecutedOnLimitReached2: it scripts a mocked
 *   cache repository's calls.
 * - testMiddlewareSerialization, testReleaseAfterIsSurvivedThroughSerialization
 *   and testCustomReleaseAfterIsRespectedWhenMiddlewareIsStoredAsJobProperty:
 *   middleware objects are built when the job is registered, not
 *   serialized with the job.
 */
final class RateLimitedTest extends TestCase {
    public async function testUnlimitedJobsAreExecuted(): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $rateLimiter->for('test', (mixed ...$_args) ==> Limit::none());

        await self::assertJobRanSuccessfully(new RateLimited('test'));
        await self::assertJobRanSuccessfully(new RateLimited('test'));
    }

    public async function testRateLimitedJobsAreNotExecutedOnLimitReached(
    ): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $rateLimiter->for('test', (mixed ...$_args) ==> Limit::perHour(1));

        await self::assertJobRanSuccessfully(new RateLimited('test'));
        await self::assertJobWasReleased(new RateLimited('test'));
    }

    public async function testRateLimitedJobsCanBeSkippedOnLimitReached(
    ): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $rateLimiter->for('test', (mixed ...$_args) ==> Limit::perHour(1));

        await self::assertJobRanSuccessfully(
            (new RateLimited('test'))->dontRelease(),
        );
        await self::assertJobWasSkipped(
            (new RateLimited('test'))->dontRelease(),
        );
    }

    public async function testJobsCanHaveConditionalRateLimits(
    ): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $rateLimiter->for(
            'test',
            (mixed ...$args) ==> ($args[0] as Job)->getName() === 'admin'
                ? Limit::none()
                : Limit::perHour(1),
        );

        await self::assertJobRanSuccessfully(new RateLimited('test'), 'admin');
        await self::assertJobRanSuccessfully(new RateLimited('test'), 'admin');

        await self::assertJobRanSuccessfully(new RateLimited('test'));
        await self::assertJobWasReleased(new RateLimited('test'));
    }

    public async function testRateLimitedJobsCanBeSkippedOnLimitReachedAndReleasedAfter(
    ): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $rateLimiter->for('test', (mixed ...$_args) ==> Limit::perHour(1));

        await self::assertJobRanSuccessfully(
            (new RateLimited('test'))->releaseAfter(60),
        );
        $job = await self::assertJobWasReleased(
            (new RateLimited('test'))->releaseAfter(60),
        );
        self::assertSame(60, $job->releaseDelay);
    }

    public async function testLimitsAreNotHitWhenAnotherLimitIsReached(
    ): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $rateLimiter->for(
            'test',
            (mixed ...$_args) ==> vec[
                Limit::perHour(10)->by('global'),
                Limit::perHour(1)->by('tenant'),
            ],
        );

        await self::assertJobRanSuccessfully(new RateLimited('test'));
        await self::assertJobWasReleased(new RateLimited('test'));
        await self::assertJobWasReleased(new RateLimited('test'));

        self::assertSame(
            1,
            await $rateLimiter->attempts(\hash('md5', 'testglobal') as string),
        );
        self::assertSame(
            1,
            await $rateLimiter->attempts(\hash('md5', 'testtenant') as string),
        );
    }

    public async function testLimitsAreNotHitWhenAnotherLimitIsReachedAndJobIsSkipped(
    ): Awaitable<void> {
        $rateLimiter = QueueMiddlewareFixture::container();
        $rateLimiter->for(
            'test',
            (mixed ...$_args) ==> vec[
                Limit::perHour(10)->by('global'),
                Limit::perHour(1)->by('tenant'),
            ],
        );

        await self::assertJobRanSuccessfully(
            (new RateLimited('test'))->dontRelease(),
        );
        await self::assertJobWasSkipped(
            (new RateLimited('test'))->dontRelease(),
        );
        await self::assertJobWasSkipped(
            (new RateLimited('test'))->dontRelease(),
        );

        self::assertSame(
            1,
            await $rateLimiter->attempts(\hash('md5', 'testglobal') as string),
        );
        self::assertSame(
            1,
            await $rateLimiter->attempts(\hash('md5', 'testtenant') as string),
        );
    }

    public async function testItCanLimitPerMinute(): Awaitable<void> {
        $clock = new \Hacklar\Clock('UTC', 946684800);
        $rateLimiter = QueueMiddlewareFixture::container($clock);
        $rateLimiter->for('test', (mixed ...$_args) ==> Limit::perMinute(3));
        $middleware = new RateLimited('test');

        for ($i = 0; $i < 3; $i++) {
            await self::assertJobRanSuccessfully($middleware);
            $clock->advance(1);
        }

        await self::assertJobWasReleased($middleware);

        $clock->setTestNow(self::at('2000-01-01 00:00:59.999'));
        await self::assertJobWasReleased($middleware);

        $clock->setTestNow(self::at('2000-01-01 00:01:00.000'));
        await self::assertJobRanSuccessfully($middleware);
    }

    public async function testItCanLimitPerSecond(): Awaitable<void> {
        $clock = new \Hacklar\Clock('UTC', 946684800);
        $rateLimiter = QueueMiddlewareFixture::container($clock);
        $rateLimiter->for('test', (mixed ...$_args) ==> Limit::perSecond(3));
        $middleware = new RateLimited('test');

        foreach (vec['00.000', '00.100', '00.200'] as $time) {
            $clock->setTestNow(self::at('2000-01-01 00:00:'.$time));
            await self::assertJobRanSuccessfully($middleware);
        }

        $clock->setTestNow(self::at('2000-01-01 00:00:00.300'));
        await self::assertJobWasReleased($middleware);

        $clock->setTestNow(self::at('2000-01-01 00:00:00.999'));
        await self::assertJobWasReleased($middleware);

        $clock->setTestNow(self::at('2000-01-01 00:00:01.000'));
        await self::assertJobRanSuccessfully($middleware);
    }

    private static function at(string $time): \DateTimeImmutable {
        return new \DateTimeImmutable($time, new \DateTimeZone('UTC'));
    }

    private static async function assertJobRanSuccessfully(
        RateLimited $middleware,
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
        RateLimited $middleware,
    ): Awaitable<FakeJob> {
        $job = new FakeJob();
        self::assertFalse(
            await QueueMiddlewareFixture::call($job, vec[$middleware]),
        );
        self::assertTrue($job->isReleased());
        return $job;
    }

    private static async function assertJobWasSkipped(
        RateLimited $middleware,
    ): Awaitable<void> {
        $job = new FakeJob();
        self::assertFalse(
            await QueueMiddlewareFixture::call($job, vec[$middleware]),
        );
        self::assertFalse($job->isReleased());
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_rate_limited_test(): Awaitable<void> {
    await (new RateLimitedTest())->run();
}
