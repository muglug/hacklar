namespace Hacklar\Test\Laravel\Queue;

use type Illuminate\Queue\{
    MaxAttemptsExceededException,
    TimeoutExceededException,
};
use type Illuminate\Queue\Jobs\SyncJob;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueExceptionTest.php.
 *
 * Laravel overrides resolveName() on a RedisJob subclass built without a
 * Redis connection; Hack's RedisJob is final and needs its queue, so the
 * job is a SyncJob whose name is the resolved display name.
 */
final class QueueExceptionTest extends TestCase {
    public function test_it_can_create_timeout_exception_for_job(): void {
        $job = self::job();
        $e = TimeoutExceededException::forJob($job);

        self::assertSame(
            'App\\Jobs\\UnderlyingJob has timed out.',
            $e->getMessage(),
        );
        self::assertSame($job, $e->job);
    }

    public function test_it_can_create_max_attempts_exception_for_job(): void {
        $job = self::job();
        $e = MaxAttemptsExceededException::forJob($job);

        self::assertSame(
            'App\\Jobs\\UnderlyingJob has been attempted too many times.',
            $e->getMessage(),
        );
        self::assertSame($job, $e->job);
    }

    private static function job(): SyncJob {
        return new SyncJob('id', 'App\\Jobs\\UnderlyingJob', 'default', 1);
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_exception_test(): Awaitable<void> {
    await (new QueueExceptionTest())->run();
}
