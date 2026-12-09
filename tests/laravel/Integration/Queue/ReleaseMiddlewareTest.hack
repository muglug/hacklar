namespace Hacklar\Test\Laravel\Integration\Queue;

use type Illuminate\Queue\Jobs\FakeJob;
use type Illuminate\Queue\Middleware\Release;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/ReleaseMiddlewareTest.php.
 *
 * The middleware runs around a recording handler (see
 * QueueMiddlewareFixture) instead of a serialized job through
 * CallQueuedHandler. Release::when() and unless() take the condition's
 * value, so the "UsingClosure" cases are left out. A job that ran is
 * settled by the queue rather than deleted by CallQueuedHandler, so it is
 * checked to be neither released nor deleted by the middleware.
 *
 * Left out (the "UsingClosure" cases; a SerializableClosure condition
 * cannot be stored with the queued middleware):
 * testJobIsReleasedWhenConditionIsTrueUsingClosure,
 * testJobRunsWhenConditionIsFalseUsingClosure,
 * testJobRunsWhenConditionIsTrueWithUnlessUsingClosure,
 * testJobIsReleasedWhenConditionIsFalseWithUnlessUsingClosure.
 */
final class ReleaseMiddlewareTest extends TestCase {
    public async function testJobIsReleasedWhenConditionIsTrue(
    ): Awaitable<void> {
        await self::assertJobWasReleased(Release::when(true, 60), 60);
    }

    public async function testJobRunsWhenConditionIsFalse(): Awaitable<void> {
        await self::assertJobRanSuccessfully(Release::when(false));
    }

    public async function testJobIsReleasedWithoutDelayByDefault(
    ): Awaitable<void> {
        await self::assertJobWasReleased(Release::when(true), 0);
    }

    public async function testJobRunsWhenConditionIsTrueWithUnless(
    ): Awaitable<void> {
        await self::assertJobRanSuccessfully(Release::unless(true));
    }

    public async function testJobIsReleasedWhenConditionIsFalseWithUnless(
    ): Awaitable<void> {
        await self::assertJobWasReleased(Release::unless(false, 60), 60);
    }

    private static async function assertJobRanSuccessfully(
        Release $middleware,
    ): Awaitable<void> {
        $job = new FakeJob();
        $handled = await QueueMiddlewareFixture::call($job, vec[$middleware]);

        self::assertFalse($job->isReleased());
        self::assertFalse($job->isDeleted());
        self::assertTrue($handled);
    }

    private static async function assertJobWasReleased(
        Release $middleware,
        int $releaseAfter,
    ): Awaitable<void> {
        $job = new FakeJob();
        $handled = await QueueMiddlewareFixture::call($job, vec[$middleware]);

        self::assertTrue($job->isReleased());
        self::assertSame($releaseAfter, $job->releaseDelay);
        self::assertFalse($job->isDeleted());
        self::assertFalse($handled);
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_release_middleware_test(
): Awaitable<void> {
    await (new ReleaseMiddlewareTest())->run();
}
