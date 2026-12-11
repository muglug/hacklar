namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\JobPolicy;
use type Illuminate\Queue\NullQueue;
use type Illuminate\Queue\Attributes\RetryFor;
use type Illuminate\Queue\Jobs\SyncJob;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueRetryForAttributeTest.php.
 *
 * Laravel's queue computes a job's expiration from its job object with
 * getJobExpiration(); Hack jobs have no job object, so the RetryFor window
 * is read into the job options with queueAttributeOptions() and becomes
 * the policy's retry window, and retryUntil() of a job running under that
 * policy is the expiration. Named arguments are positional in Hack.
 *
 * Left out:
 * - testRetryUntilMethodTakesPrecedenceOverTheAttribute and
 *   testRetryUntilPropertyTakesPrecedenceOverTheAttribute: there is no job
 *   object with a retryUntil method or property.
 * - testQueuedNotificationUsesTheAttribute and the queued listener cases:
 *   notifications and listeners are queued as registered jobs with their
 *   own options. testQueuedMailableUsesTheAttribute checks
 *   SendQueuedMailable::retryUntil(); the NullQueue expiration half needs
 *   a job object.
 *
 * Left out by name:
 * - Queued listeners are registered jobs with their options, not listener
 *   classes carrying the attribute: testQueuedListenerUsesTheAttribute.
 */
final class QueueRetryForAttributeTest extends TestCase {
    public function testJobExpirationIsCalculatedFromTheAttribute(): void {
        self::assertSame(90, self::retryFor(RetryForAttributeJob::class));
        $before = \time();
        $until = self::expiration(RetryForAttributeJob::class);
        self::assertTrue($until is int && $until >= $before + 90);
        self::assertTrue($until is int && $until <= \time() + 90);
    }

    public function testAttributeAcceptsMinutesAndHours(): void {
        self::assertSame(90, (new RetryFor(90))->retryFor);
        self::assertSame(600, (new RetryFor(0, 10))->retryFor);
        self::assertSame(36000, (new RetryFor(0, 0, 10))->retryFor);
        self::assertSame(5430, (new RetryFor(30, 30, 1))->retryFor);
    }

    public function testJobExpirationIsCalculatedFromNamedUnits(): void {
        self::assertSame(
            600,
            self::retryFor(RetryForAttributeJobUsingMinutes::class),
        );
        self::assertSame(
            14400,
            self::retryFor(RetryForAttributeJobUsingHours::class),
        );
    }

    public function testJobExpirationIsInheritedFromAParentClassAttribute(
    ): void {
        self::assertSame(90, self::retryFor(RetryForAttributeChildJob::class));
    }

    public function testJobExpirationIsNullWithoutTheAttribute(): void {
        self::assertNull(
            self::retryFor(RetryForAttributeJobWithoutAttribute::class),
        );
        self::assertNull(
            self::expiration(RetryForAttributeJobWithoutAttribute::class),
        );
    }

    public function testQueuedMailableUsesTheAttribute(): void {
        $before = \time();
        $until = (
            new \Illuminate\Mail\SendQueuedMailable(
                new RetryForAttributeMailable(),
            )
        )->retryUntil();
        self::assertTrue($until is int && $until >= $before + 90);
        self::assertTrue($until is int && $until <= \time() + 90);
        self::assertNull(
            (
                new \Illuminate\Mail\SendQueuedMailable(
                    new \Illuminate\Mail\Mailable(),
                )
            )->retryUntil(),
        );
    }

    private static function retryFor(class<mixed> $job): ?int {
        return NullQueue::queueAttributeOptions($job)['retry_for'] ?? null;
    }

    private static function expiration(class<mixed> $job): ?int {
        $policy = new JobPolicy(NullQueue::queueAttributeOptions($job));
        return (
            new SyncJob('id', 'job', 'default', 1, 'sync', null, null, $policy)
        )
            ->retryUntil();
    }
}

<<RetryFor(90), __Sealed(RetryForAttributeChildJob::class)>>
class RetryForAttributeJob {}

final class RetryForAttributeChildJob extends RetryForAttributeJob {}

<<RetryFor(0, 10)>>
final class RetryForAttributeJobUsingMinutes {}

<<RetryFor(0, 0, 4)>>
final class RetryForAttributeJobUsingHours {}

final class RetryForAttributeJobWithoutAttribute {}

<<RetryFor(90)>>
final class RetryForAttributeMailable extends \Illuminate\Mail\Mailable {}

<<__EntryPoint>>
async function laravel_queue_queue_retry_for_attribute_test(): Awaitable<void> {
    await (new QueueRetryForAttributeTest())->run();
}
