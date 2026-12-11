namespace Hacklar\Test\Laravel\Integration\Queue;

use namespace HH\Lib\Str;
use type HackCompat\Bus\DebouncedJob;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\DebounceLock;
use type Illuminate\Cache\{ArrayStore, Repository};

/**
 * Port of laravel/framework tests/Integration/Queue/DebouncedJobTest.php,
 * the cases on DebounceLock itself.
 *
 * Hack differences: the lock reads a HackCompat\Bus\DebouncedJob
 * descriptor (the job's class, debounce ID, delay and maximum wait) where
 * Laravel duck-types the job; the cache is an array repository. A job with
 * a display name is keyed by its md5 hash, as unique jobs are.
 * Left out: the worker-driven cases (testDebouncedJobDispatchesAndExecutes,
 * testSupersededDebouncedJobIsSkipped, testTokenPersistsAfterSuccessfulExecution,
 * testFailedDebouncedJobStillCallsHandler,
 * testJobDebouncedEventFiresForSupersededJob,
 * testDebounceOwnerSurvivesSerialization,
 * testDifferentDebounceIdsDoNotInterfere, testQueueFakeCapturesDebouncedJob,
 * testJobExecutesWhenCacheTokenIsEvicted,
 * testSupersededDebouncedJobDoesNotDispatchChain,
 * testDebounceViaUsesCustomCacheStore, testMaxDebounceWait*,
 * testDebounceWithoutMaxWaitAllowsIndefiniteDelay,
 * testChildDebouncedJobInheritsFromParent): the queue worker's debounce
 * middleware is not ported; testDebouncedAndUniqueThrowsLogicException is
 * in Bus/BusPendingDispatchTest.
 * The wildcard groups above, by name:
 * testMaxDebounceWaitForcesImmediateExecution,
 * testMaxDebounceWaitStartsOverAfterTheDebouncedJobRuns,
 * testMaxDebounceWaitIsNotReleasedWhenMiddlewareReleasesTheJob.
 */
final class DebouncedJobTest extends TestCase {
    public function testDebounceLockKeyFormat(): void {
        $key = DebounceLock::getKey(self::job());

        self::assertTrue(Str\starts_with($key, 'laravel_debounced_job:'));
        self::assertTrue(Str\ends_with($key, ':entity-1'));
        self::assertSame(
            'laravel_debounced_job:DebouncedTestJob:entity-1',
            $key,
        );
        self::assertSame(
            'laravel_debounced_job:'.\md5('Named job').':entity-1',
            DebounceLock::getKey(new DebouncedJob(
                'DebouncedTestJob',
                'entity-1',
                30,
                null,
                null,
                'Named job',
            )),
        );
    }

    public async function testOwnerAwareReleaseDoesNotWipeNewerLock(
    ): Awaitable<void> {
        $lock = new DebounceLock(new Repository(new ArrayStore()));
        $jobA = self::job();
        $jobB = self::job();

        $ownerA = (await $lock->acquire($jobA))['owner'];
        $ownerB = (await $lock->acquire($jobB))['owner'];

        await $lock->release($jobA, $ownerA);

        self::assertSame($ownerB, await $lock->getCurrentOwner($jobB));
    }

    public async function testReleaseClearsMaxWaitTimestamp(): Awaitable<void> {
        $cache = new Repository(new ArrayStore());
        $lock = new DebounceLock($cache);
        $job = new DebouncedJob('DebouncedWithMaxWaitJob', 'entity-1', 30, 60);

        $first = await $lock->acquire($job);
        self::assertFalse($first['maxWaitExceeded']);

        await $lock->release($job, $first['owner']);
        self::assertNull(
            await $cache->get(
                DebounceLock::getKey($job).':first_dispatched_at',
            ),
        );

        $second = await $lock->acquire($job);
        self::assertFalse($second['maxWaitExceeded']);
    }

    private static function job(): DebouncedJob {
        return new DebouncedJob('DebouncedTestJob', 'entity-1', 30);
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_debounced_job_test(): Awaitable<void> {
    await (new DebouncedJobTest())->run();
}
