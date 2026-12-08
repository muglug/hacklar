namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\JobPolicy;
use type Illuminate\Queue\{InteractsWithQueue, ManuallyFailedException};
use type Illuminate\Queue\Jobs\{FakeJob, SyncJob};
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/InteractsWithQueueTest.php.
 *
 * Laravel overrides backoff() and attempts() on an anonymous FakeJob
 * subclass; Hack has no anonymous classes and FakeJob is final, so the
 * backoff cases use a SyncJob whose policy carries the backoff delays and
 * whose attempt number is the attempt count. The string-to-exception case
 * checks the FakeJob's recorded failure rather than a mock expectation.
 * Laravel's backoff may be a single integer; a Hack policy's backoff is a
 * list, so the single value is a one-item list.
 */
final class InteractsWithQueueTest extends TestCase {
    public function testCreatesAnExceptionFromString(): void {
        $job = (new InteractsWithQueueJob())->withFakeQueueInteractions();
        $job->fail('Whoops!');

        $job->assertFailedWith('Whoops!');
        $fake = $job->job as FakeJob;
        self::assertInstanceOf(
            ManuallyFailedException::class,
            $fake->failedWith,
        );
        self::assertSame('Whoops!', $fake->failedWith?->getMessage());
    }

    public function testReleaseUsingBackoffUsesTheDelayForTheCurrentAttempt(
    ): void {
        $job = self::jobWithBackoff(vec[10, 30, 60], 2);
        $job->releaseUsingBackoff();
        self::assertSame(30, ($job->job as SyncJob)->releaseDelay);
    }

    public function testReleaseUsingBackoffUsesTheLastDelayWhenAttemptsExceedTheSchedule(
    ): void {
        $job = self::jobWithBackoff(vec[10, 30, 60], 5);
        $job->releaseUsingBackoff();
        self::assertSame(60, ($job->job as SyncJob)->releaseDelay);
    }

    public function testReleaseUsingBackoffSupportsASingleValue(): void {
        $job = self::jobWithBackoff(vec[15], 3);
        $job->releaseUsingBackoff();
        self::assertSame(15, ($job->job as SyncJob)->releaseDelay);
    }

    public function testReleaseUsingBackoffReleasesImmediatelyWithoutABackoff(
    ): void {
        $job = self::jobWithBackoff(vec[], 1);
        $job->releaseUsingBackoff();
        $queued = $job->job as SyncJob;
        self::assertTrue($queued->isReleased());
        self::assertSame(0, $queued->releaseDelay);
    }

    private static function jobWithBackoff(
        vec<int> $backoff,
        int $attempts,
    ): InteractsWithQueueJob {
        $job = new InteractsWithQueueJob();
        $job->setJob(new SyncJob(
            'id',
            'job',
            'default',
            $attempts,
            'sync',
            null,
            null,
            new JobPolicy(shape('backoff' => $backoff)),
        ));
        return $job;
    }
}

final class InteractsWithQueueJob {
    use InteractsWithQueue;
}

<<__EntryPoint>>
async function laravel_queue_interacts_with_queue_test(): Awaitable<void> {
    await (new InteractsWithQueueTest())->run();
}
