namespace Hacklar\Test\Laravel\Integration\Queue;

use type HackCompat\Bus\UniqueJob;
use type HackCompat\Queue\UniqueJobEvents;
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\{Dispatcher as BusDispatcher, UniqueLock};
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Bus\PendingDispatch;
use type Illuminate\Log\Context\Repository as ContextRepository;
use type Illuminate\Queue\Events\UniqueJobSkipped;
use type Illuminate\Support\Facades\{Bus, Context, Facade};

/**
 * Port of laravel/framework tests/Integration/Queue/UniqueJobTest.php.
 *
 * Hack differences: jobs are bus commands, and their uniqueness is the
 * HackCompat\Bus\UniqueJob descriptor PendingDispatch takes (job class,
 * uniqueId, uniqueFor, uniqueVia and an optional display name) in place
 * of ShouldBeUnique and the duck-typed methods. As in Laravel, the lock
 * key names the job's class unless it has a display name, which is hashed
 * with md5 (HHVM has no xxh128). The failing connection is a bus
 * dispatcher whose queue resolver throws.
 * Left out: the worker cases (testLockIsReleasedForSuccessfulJobs,
 * testLockIsReleasedForFailedJobs, testLockIsNotReleasedForJobRetries,
 * testLockIsNotReleasedForJobReleases,
 * testLockCanBeReleasedBeforeProcessing, the two
 * testRetryOf...UniqueUntilProcessingJob... cases and the two
 * ModelNotFoundException cases): Hacklar\JobQueue keeps the processing
 * locks (startUnique), covered by tests/job_queue.hack. The QueueFake lock
 * cases (testQueueFake...), the rolled-back transaction cases and the
 * listener cases (unique queued listeners are not ported).
 *
 * Left out by name:
 * - Worker retry and ModelNotFoundException lock cases (Hacklar\JobQueue
 *   keeps the processing locks, covered by tests/job_queue.hack):
 *   testRetryOfUniqueUntilProcessingJobDoesNotReleaseSubsequentLock,
 *   testRetryOfOwnerlessUniqueUntilProcessingJobDoesNotReleaseSubsequentLock,
 *   testLockIsReleasedOnModelNotFoundException,
 *   testModelNotFoundExceptionDoesNotReleaseSubsequentLock.
 * - QueueFake lock cases: testQueueFakeReleasesUniqueJobLocksBetweenFakes,
 *   testQueueFakeForReleasesUniqueJobLocks,
 *   testQueueFakeExceptForReleasesUniqueJobLocks,
 *   testQueueFakePreservesUniqueJobLockWithinTest.
 * - Rolled-back transaction and unique queued listener cases (unique queued
 *   listeners are not ported):
 *   testQueueFakeReleasesUniqueListenerLocksBetweenFakes,
 *   testQueueFakeForReleasesUniqueListenerLocks,
 *   testRolledBackPushDoesNotReleaseAnotherDispatchesUniqueLock,
 *   testRolledBackQueuedListenerReleasesItsUniqueLock,
 *   testListenerLockIsReleasedWhenPushingToTheQueueFails.
 */
final class UniqueJobTest extends TestCase {
    private Repository $cache;

    public function __construct() {
        $this->cache = new Repository(new ArrayStore());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->cache = new Repository(new ArrayStore());
        $container = new Container();
        $container->instance<Repository>($this->cache);
        Container::setInstance($container);
        Context::swap(new ContextRepository());
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Container::setInstance(new Container());
    }

    public async function testUniqueJobsAreNotDispatched(): Awaitable<void> {
        $bus = Bus::fake();

        await self::dispatch(new UniqueJob(nameof UniqueTestJob));
        $bus->assertDispatched(nameof UniqueTestJob);

        self::assertFalse(
            await $this->cache
                ->lock(self::getLockKey(nameof UniqueTestJob), 10)
                ->acquire(),
        );

        $bus->assertDispatchedTimes(nameof UniqueTestJob, 1);
        await self::dispatch(new UniqueJob(nameof UniqueTestJob));
        $bus->assertDispatchedTimes(nameof UniqueTestJob, 1);
    }

    public async function testUniqueJobEmitsUniqueJobSkippedEventWhenAlreadyAcquired(
    ): Awaitable<void> {
        Bus::fake();
        $events = new Dispatcher<UniqueJobSkipped>();
        Container::getInstance()
            ->instance<UniqueJobEvents>(new UniqueJobEvents($events));
        $recorded = new \HH\Lib\Ref(vec<UniqueJob>[]);
        $events->listen(async $event ==> {
            $recorded->value[] = $event->job;
            return null;
        });

        await self::dispatch(new UniqueJob(nameof UniqueTestJob));
        self::assertSame(vec[], $recorded->value);

        await self::dispatch(new UniqueJob(nameof UniqueTestJob));
        self::assertCount(1, $recorded->value);
        self::assertSame(nameof UniqueTestJob, $recorded->value[0]->job);
    }

    public async function testUniqueJobWithViaDispatched(): Awaitable<void> {
        $bus = Bus::fake();
        $via = new Repository(new ArrayStore());

        await self::dispatch(new UniqueJob(nameof UniqueViaJob, '', 0, $via));

        $bus->assertDispatched(nameof UniqueViaJob);
        self::assertFalse(
            await $via->lock(self::getLockKey(nameof UniqueViaJob), 10)
                ->acquire(),
        );
    }

    public async function testLockIsReleasedWhenPushingToTheQueueFails(
    ): Awaitable<void> {
        Bus::swap(
            new BusDispatcher(($_connection, $_queue) ==> {
                throw new \RuntimeException('Queue unavailable.');
            }),
        );

        try {
            await self::dispatch(new UniqueJob(nameof UniqueTestJob));
        } catch (\RuntimeException $_) {
        }

        self::assertTrue(
            await $this->cache
                ->lock(self::getLockKey(nameof UniqueTestJob), 10)
                ->acquire(),
        );
    }

    public async function testLockUsesDisplayNameWhenAvailable(
    ): Awaitable<void> {
        $bus = Bus::fake();
        $lockKey =
            'laravel_unique_job:'.\md5('App\\Actions\\UniqueTestAction').':';
        $job = () ==> new UniqueJob(
            nameof UniqueTestJobWithDisplayName,
            '',
            0,
            null,
            'App\\Actions\\UniqueTestAction',
        );

        await self::dispatch($job());
        $bus->assertDispatched(nameof UniqueTestJobWithDisplayName);
        self::assertFalse(await $this->cache->lock($lockKey, 10)->acquire());

        await self::dispatch($job());
        $bus->assertDispatchedTimes(nameof UniqueTestJobWithDisplayName, 1);
    }

    public function testUniqueLockCreatesKeyWithClassName(): void {
        self::assertSame(
            'laravel_unique_job:'.nameof UniqueTestJob.':',
            UniqueLock::getKey(new UniqueJob(nameof UniqueTestJob)),
        );
    }

    public function testUniqueLockCreatesKeyWithIdAndClassName(): void {
        self::assertSame(
            'laravel_unique_job:'.nameof UniqueIdTestJob.':unique-id-1',
            UniqueLock::getKey(
                new UniqueJob(nameof UniqueIdTestJob, 'unique-id-1'),
            ),
        );
    }

    public function testUniqueLockCreatesKeyWithDisplayNameWhenAvailable(
    ): void {
        self::assertSame(
            'laravel_unique_job:'.
            \md5('App\\Actions\\UniqueTestAction').
            ':unique-id-2',
            UniqueLock::getKey(self::displayNamed()),
        );
    }

    public function testUniqueLockCreatesKeyWithIdAndDisplayNameWhenAvailable(
    ): void {
        self::assertSame(
            'laravel_unique_job:'.
            \md5('App\\Actions\\UniqueTestAction').
            ':unique-id-2',
            UniqueLock::getKey(self::displayNamed()),
        );
    }

    private static function displayNamed(): UniqueJob {
        return new UniqueJob(
            nameof UniqueIdTestJobWithDisplayName,
            'unique-id-2',
            0,
            null,
            'App\\Actions\\UniqueTestAction',
        );
    }

    private static function getLockKey(string $job): string {
        return 'laravel_unique_job:'.$job.':';
    }

    private static async function dispatch(UniqueJob $unique): Awaitable<void> {
        await (
            new PendingDispatch(
                new QueuedCommand(
                    shape('name' => $unique->job, 'payload' => ''),
                ),
                $unique,
            )
        )->dispatch();
    }
}

final class UniqueTestJob {}
final class UniqueIdTestJob {}
final class UniqueViaJob {}
final class UniqueTestJobWithDisplayName {}
final class UniqueIdTestJobWithDisplayName {}

<<__EntryPoint>>
async function laravel_integration_queue_unique_job_test(): Awaitable<void> {
    await (new UniqueJobTest())->run();
}
