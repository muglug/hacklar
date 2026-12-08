namespace Hacklar\Test\Laravel\Integration\Queue;

use type Illuminate\Cache\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Queue\Jobs\FakeJob;
use type Illuminate\Queue\Middleware\WithoutOverlapping;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/WithoutOverlappingJobsTest.php.
 *
 * The middleware runs around a recording handler (see
 * QueueMiddlewareFixture) over a FakeJob, with a container whose cache
 * repository holds the locks in an array store. Lock keys hold the job
 * name where Laravel's hold the job class. A job that is neither run nor
 * released is deleted by the queue's settlement, so the skipped case
 * checks it was not released.
 *
 * Left out: testGetLockUsesDisplayName, since a Hack job's name is its
 * display name and Laravel hashes display names with xxh128, which HHVM
 * lacks.
 */
final class WithoutOverlappingJobsTest extends TestCase {
    public async function testNonOverlappingJobsAreExecuted(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $job = new FakeJob();

        self::assertTrue(
            await QueueMiddlewareFixture::call(
                $job,
                vec[new WithoutOverlapping()],
            ),
        );
        self::assertFalse($job->isReleased());

        $lockKey = (new WithoutOverlapping())->getLockKey($job);
        self::assertTrue(await self::cache()->lock($lockKey, 10)->acquire());
    }

    public async function testLockIsReleasedOnJobExceptions(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $job = new FakeJob();

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> QueueMiddlewareFixture::call(
                $job,
                vec[new WithoutOverlapping()],
                new \Exception(),
            ),
        );

        $lockKey = (new WithoutOverlapping())->getLockKey($job);
        self::assertTrue(await self::cache()->lock($lockKey, 10)->acquire());
    }

    public async function testOverlappingJobsAreReleased(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $job = new FakeJob();
        $lockKey = (new WithoutOverlapping())->getLockKey($job);
        await self::cache()->lock($lockKey, 10)->acquire();

        self::assertFalse(
            await QueueMiddlewareFixture::call(
                $job,
                vec[new WithoutOverlapping()],
            ),
        );
        self::assertTrue($job->isReleased());
    }

    public async function testOverlappingJobsCanBeSkipped(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $job = new FakeJob();
        $lockKey = (new WithoutOverlapping())->getLockKey($job);
        await self::cache()->lock($lockKey, 10)->acquire();

        self::assertFalse(
            await QueueMiddlewareFixture::call(
                $job,
                vec[(new WithoutOverlapping())->dontRelease()],
            ),
        );
        self::assertFalse($job->isReleased());
    }

    public async function testCanShareKeyAcrossJobs(): Awaitable<void> {
        QueueMiddlewareFixture::container();
        $other = new FakeJob();
        $other->name = 'other';
        $lockKey = (new WithoutOverlapping())->shared()->getLockKey($other);
        await self::cache()->lock($lockKey, 10)->acquire();

        $job = new FakeJob();
        self::assertFalse(
            await QueueMiddlewareFixture::call(
                $job,
                vec[(new WithoutOverlapping())->shared()],
            ),
        );
        self::assertTrue($job->isReleased());
    }

    public function testGetLock(): void {
        $job = new FakeJob();
        $job->name = 'App\\Jobs\\OverlappingTestJob';

        self::assertSame(
            'laravel-queue-overlap:App\\Jobs\\OverlappingTestJob:key',
            (new WithoutOverlapping('key'))->getLockKey($job),
        );
        self::assertSame(
            'laravel-queue-overlap:key',
            (new WithoutOverlapping('key'))->shared()->getLockKey($job),
        );
        self::assertSame(
            'prefix:App\\Jobs\\OverlappingTestJob:key',
            (new WithoutOverlapping('key'))->withPrefix('prefix:')
                ->getLockKey($job),
        );
        self::assertSame(
            'prefix:key',
            (new WithoutOverlapping('key'))->withPrefix('prefix:')
                ->shared()
                ->getLockKey($job),
        );
    }

    public function testExpireAfterTakesSeconds(): void {
        self::assertSame(
            30,
            (new WithoutOverlapping('key'))->expireAfter(30)->expiresAfter,
        );
    }

    private static function cache(): Repository {
        return Container::getInstance()->make<Repository>();
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_without_overlapping_jobs_test(
): Awaitable<void> {
    await (new WithoutOverlappingJobsTest())->run();
}
