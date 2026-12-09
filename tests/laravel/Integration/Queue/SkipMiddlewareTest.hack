namespace Hacklar\Test\Laravel\Integration\Queue;

use type Illuminate\Queue\Jobs\FakeJob;
use type Illuminate\Queue\Middleware\Skip;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/SkipMiddlewareTest.php.
 *
 * The middleware runs around a recording handler (see
 * QueueMiddlewareFixture) instead of a serialized job through
 * CallQueuedHandler. Skip::when() and unless() take the condition's value,
 * since Hack cannot take a bool or a closure in one parameter, so the
 * "UsingClosure" cases are left out. CallQueuedHandler's deletion of the
 * finished job is the queue's settlement here, so the job is checked to be
 * neither released nor failed.
 *
 * Left out (the "UsingClosure" cases; a SerializableClosure condition
 * cannot be stored with the queued middleware):
 * testJobIsSkippedWhenConditionIsTrueUsingClosure,
 * testJobIsNotSkippedWhenConditionIsFalseUsingClosure,
 * testJobIsNotSkippedWhenConditionIsTrueWithUnlessUsingClosure,
 * testJobIsSkippedWhenConditionIsFalseWithUnlessUsingClosure.
 */
final class SkipMiddlewareTest extends TestCase {
    public async function testJobIsSkippedWhenConditionIsTrue(
    ): Awaitable<void> {
        await self::assertJobWasSkipped(Skip::when(true));
    }

    public async function testJobIsNotSkippedWhenConditionIsFalse(
    ): Awaitable<void> {
        await self::assertJobRanSuccessfully(Skip::when(false));
    }

    public async function testJobIsNotSkippedWhenConditionIsTrueWithUnless(
    ): Awaitable<void> {
        await self::assertJobRanSuccessfully(Skip::unless(true));
    }

    public async function testJobIsSkippedWhenConditionIsFalseWithUnless(
    ): Awaitable<void> {
        await self::assertJobWasSkipped(Skip::unless(false));
    }

    private static async function assertJobRanSuccessfully(
        Skip $middleware,
    ): Awaitable<void> {
        await self::assertJobHandled($middleware, true);
    }

    private static async function assertJobWasSkipped(
        Skip $middleware,
    ): Awaitable<void> {
        await self::assertJobHandled($middleware, false);
    }

    private static async function assertJobHandled(
        Skip $middleware,
        bool $expectedHandledValue,
    ): Awaitable<void> {
        $job = new FakeJob();
        $handled = await QueueMiddlewareFixture::call($job, vec[$middleware]);

        self::assertFalse($job->isReleased());
        self::assertFalse($job->hasFailed());
        self::assertSame($expectedHandledValue, $handled);
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_skip_middleware_test(
): Awaitable<void> {
    await (new SkipMiddlewareTest())->run();
}
