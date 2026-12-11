namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Hacklar\{JobQueue, ReleaseJob};
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{
    ProcessQueuedJob,
    Worker,
    WorkerEvent,
    WorkerOptions,
    WorkerStopReason,
};
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobFailed,
    JobPopped,
    JobPopping,
    JobProcessed,
    JobProcessing,
    JobReleased,
    JobReleasedAfterException,
    WorkerIdle,
    WorkerStarting,
    WorkerStopping,
};
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueWorkerTest.php.
 *
 * Laravel's worker pops Job objects from queue connections and runs them
 * itself. Here the worker drives one callback per queue, which processes
 * the next job and reports whether there was one, and a job's attempt,
 * release, backoff and failure handling belongs to Hacklar\JobQueue. So
 * the loop cases drive the worker with WorkerFakeJob callbacks, and the
 * job cases push managed jobs onto a JobQueue in an in-memory SQLite
 * database and run them through runNextJob, checking the typed worker
 * events and the queue's state where Laravel inspects the fake job. The
 * worker is final and reads the wall clock, so the empty-for cases sleep
 * for real with sub-second intervals instead of advancing a fake time.
 * Worker events go to a typed dispatcher rather than an EventFake.
 *
 * Left out here: the cases that drive Laravel's popped Job objects
 * (exception reporting, shouldStopRetries, expired and exceeded attempts,
 * deleted jobs, popUsing, killUsing and lost connections), which
 * QueueWorkerPoppedJobTest ports against Worker::runNextJobOn and process.
 * By name, ported in QueueWorkerPoppedJobTest:
 * testExceptionIsReportedIfConnectionThrowsExceptionOnJobPop,
 * testJobIsFailedIfExceptionHandlerSaysItShouldntRetry,
 * testJobExceptionsCanBeReportedUsingCustomCallback,
 * testJobIsNotReleasedIfItHasExpired,
 * testJobIsFailedIfItHasAlreadyExceededMaxAttempts,
 * testJobIsFailedIfItHasAlreadyExpired, testJobDoesNotFireIfDeleted,
 * testWorkerPicksJobUsingCustomCallbacks,
 * testWorkerCanBeKilledUsingCustomCallback,
 * testWorkerStopsWithLostConnectionReason,
 * testWorkerDoesNotStopOnLostConnectionWhenDisabled.
 * Also left out:
 * - testExceptionIsNotReportedIfReportJobExceptionsIsDisabled: without a
 *   report callback the worker writes to error_log, which a test cannot
 *   observe.
 * - The crash-marker cases, which need a job payload with
 *   countCrashesAsExceptions; a Hack Job's payload() does not carry that
 *   flag: testCrashesAreNotCountedUnlessTheJobCountsCrashesAsExceptions,
 *   testJobIsFailedIfTheWorkerDiedWhileProcessingItAndItHasExceededMaxExceptions,
 *   testAttemptsThatFinishDoNotLeaveTheirMarkerBehind.
 * - testWorkerMemoryExceededWhenMemoryIsAPercentage: it overrides
 *   currentMemoryUsage, and the worker is final.
 * - The interruptible-job and timeout-handler cases: HHVM cannot raise
 *   SIGALRM handlers inside a running job; JobQueue enforces timeouts
 *   cooperatively (tests/queue_worker_timeouts.hack):
 *   testInterruptibleJobIsNotifiedOnSignal,
 *   testJobInterruptedEventIsDispatchedForInterruptibleJobs,
 *   testInterruptibleJobIsNotifiedWhenTheJobTimesOut,
 *   testTimeoutIsStillHandledWhenNotifyingTheJobFails.
 */
final class QueueWorkerTest extends TestCase {
    public async function testJobCanBeFired(): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        await $queue->push('worker.fake', 'success');

        await self::runNextJob(
            $queue,
            $worker,
            $events,
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertSame(1, self::count($events, $e ==> $e is JobPopping));
        self::assertSame(1, self::count($events, $e ==> $e is JobPopped));
        self::assertSame(1, self::count($events, $e ==> $e is JobProcessing));
        self::assertSame(1, self::count($events, $e ==> $e is JobProcessed));
        $processed = C\find($events->value, $e ==> $e is JobProcessed)
            as JobProcessed;
        self::assertTrue($processed->duration is float);
    }

    public async function testJobPoppingEvent(): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        await $queue->push('worker.fake', 'success');

        await self::runNextJob(
            $queue,
            $worker,
            $events,
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertSame(1, self::count($events, $e ==> $e is JobPopping));
        $popping = C\find($events->value, $e ==> $e is JobPopping)
            as JobPopping;
        self::assertSame('database', $popping->connectionName);
        self::assertSame('queue', $popping->queue);
    }

    public async function testWorkerCanWorkUntilQueueIsEmpty(
    ): Awaitable<void> {
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 3, null);
        $workerOptions->stopWhenEmpty = true;
        list($worker, $events) = self::worker();
        $firstJob = new WorkerFakeJob();
        $secondJob = new WorkerFakeJob();

        $status = await self::daemon(
            $worker,
            dict['queue' => vec[$firstJob, $secondJob]],
            $workerOptions,
        );

        self::assertTrue($secondJob->fired);
        self::assertSame(0, $status);
        $stopping = self::stopping($events);
        self::assertSame(2, $stopping->jobsProcessed);
    }

    public async function testWorkerStopsWhenQueueIsEmptyForConfiguredSeconds(
    ): Awaitable<void> {
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 0.5, null);
        $workerOptions->stopWhenEmptyFor = 1;
        list($worker, $events) = self::worker();

        $status =
            await self::daemon($worker, dict['queue' => vec[]], $workerOptions);

        self::assertSame(0, $status);
        self::assertSame(2, self::count($events, $e ==> $e is WorkerIdle));
        $stopping = self::stopping($events);
        self::assertSame(0, $stopping->status);
        self::assertSame(WorkerStopReason::QueueEmptyFor, $stopping->reason);
    }

    public async function testWorkerResetsQueueEmptyTimerAfterProcessingJob(
    ): Awaitable<void> {
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 0.5, null);
        $workerOptions->stopWhenEmptyFor = 1;
        list($worker, $events) = self::worker();
        // The job outlasts the empty-for limit, so a worker that kept
        // timing from its start would stop without idling again.
        $job = new WorkerFakeJob(async $_job ==> {
            await \HH\Asio\usleep(1200000);
        });

        $status = await self::daemon(
            $worker,
            dict['queue' => vec[$job]],
            $workerOptions,
        );

        self::assertTrue($job->fired);
        self::assertSame(0, $status);
        self::assertSame(2, self::count($events, $e ==> $e is WorkerIdle));
        $stopping = self::stopping($events);
        self::assertSame(0, $stopping->status);
        self::assertSame(WorkerStopReason::QueueEmptyFor, $stopping->reason);
    }

    public async function testWorkerStopsWhenMemoryExceeded(): Awaitable<void> {
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 3, null);
        $workerOptions->memory = 1;
        list($worker, $_events) = self::worker();
        $firstJob = new WorkerFakeJob();
        $secondJob = new WorkerFakeJob();

        $status = await self::daemon(
            $worker,
            dict['queue' => vec[$firstJob, $secondJob]],
            $workerOptions,
        );

        self::assertTrue($firstJob->fired);
        self::assertFalse($secondJob->fired);
        self::assertSame(12, $status);
    }

    public function testWorkerMemoryExceededWhenMemoryIsZero(): void {
        list($worker, $_events) = self::worker();
        self::assertFalse($worker->memoryExceeded(0));
    }

    public function testWorkerMemoryExceededWhenMemoryGreaterThanZero(): void {
        list($worker, $_events) = self::worker();
        self::assertTrue($worker->memoryExceeded(1));
    }

    public function testWorkerMemoryExceededWhenMemoryIsNegative(): void {
        list($worker, $_events) = self::worker();
        self::assertFalse($worker->memoryExceeded(-1));
    }

    public async function testJobCanBeFiredBasedOnPriority(): Awaitable<void> {
        list($worker, $_events) = self::worker();
        $highJob = new WorkerFakeJob();
        $secondHighJob = new WorkerFakeJob();
        $lowJob = new WorkerFakeJob();
        $queues = dict[
            'high' => self::lane(vec[$highJob, $secondHighJob]),
            'low' => self::lane(vec[$lowJob]),
        ];
        $run = () ==> $worker->runNextJob(
            'default',
            $queues,
            new WorkerOptions('default', vec[], 128, null, 3, null),
            null,
            async $_ ==> {},
        );

        await $run();
        self::assertTrue($highJob->fired);
        self::assertFalse($secondHighJob->fired);
        self::assertFalse($lowJob->fired);

        await $run();
        self::assertTrue($secondHighJob->fired);
        self::assertFalse($lowJob->fired);

        await $run();
        self::assertTrue($lowJob->fired);
    }

    public async function testWorkerSleepsWhenQueueIsEmpty(): Awaitable<void> {
        list($worker, $_events) = self::worker();
        $sleptFor = new Ref<?int>(null);

        await $worker->runNextJob(
            'default',
            dict['queue' => self::lane(vec[])],
            new WorkerOptions('default', vec[], 128, null, 5, null),
            null,
            async $milliseconds ==> {
                $sleptFor->value = $milliseconds;
            },
        );

        self::assertSame(5000, $sleptFor->value);
    }

    public async function testJobIsReleasedOnException(): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        await $queue->push('worker.fake', 'throw');

        $reported = await self::runNextJob(
            $queue,
            $worker,
            $events,
            self::options(null, vec[10]),
        );

        self::assertSame('throw', $reported?->getMessage());
        $released = C\find(
            $events->value,
            $e ==> $e is JobReleasedAfterException,
        ) as JobReleasedAfterException;
        self::assertSame(10, $released->backoff);
        self::assertSame(0, (await $queue->status())['failed']);
        self::assertSame(
            1,
            self::count($events, $e ==> $e is JobExceptionOccurred),
        );
        self::assertSame(0, self::count($events, $e ==> $e is JobProcessed));
    }

    public async function testJobAttemptedEventIsDispatched(): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        $id = await $queue->push('worker.fake', 'throw');

        await self::runNextJob(
            $queue,
            $worker,
            $events,
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertSame(1, self::count($events, $e ==> $e is JobAttempted));
        $attempted = C\find($events->value, $e ==> $e is JobAttempted)
            as JobAttempted;
        self::assertSame('database', $attempted->connectionName);
        self::assertSame($id, $attempted->job['id']);
        self::assertSame('throw', $attempted->exception?->getMessage());
        self::assertFalse($attempted->successful());
        self::assertTrue($attempted->duration is float);
        self::assertGreaterThan(0.0, $attempted->memoryUsage ?? 0.0);
    }

    public async function testJobIsNotReleasedIfItHasExceededMaxAttempts(
    ): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        await $queue->push('worker.fake', 'throw');
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 3, null);
        $workerOptions->maxTries = 1;

        $reported =
            await self::runNextJob($queue, $worker, $events, $workerOptions);

        self::assertSame('throw', $reported?->getMessage());
        self::assertSame(
            0,
            self::count($events, $e ==> $e is JobReleasedAfterException),
        );
        $failed = C\find($events->value, $e ==> $e is JobFailed) as JobFailed;
        self::assertSame('throw', $failed->exception->getMessage());
        self::assertSame(1, (await $queue->status())['failed']);
        self::assertSame(
            1,
            self::count($events, $e ==> $e is JobExceptionOccurred),
        );
        self::assertSame(0, self::count($events, $e ==> $e is JobProcessed));
    }

    public async function testJobBasedMaxRetries(): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        await $queue->push('worker.fake', 'throw-with-tries');
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 3, null);
        $workerOptions->maxTries = 1;

        await self::runNextJob($queue, $worker, $events, $workerOptions);

        self::assertSame(0, self::count($events, $e ==> $e is JobFailed));
        self::assertSame(0, (await $queue->status())['failed']);
    }

    public async function testJobBasedFailedDelay(): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        await $queue->push('worker.fake', 'throw-with-backoff');

        await self::runNextJob(
            $queue,
            $worker,
            $events,
            self::options(0, vec[3]),
        );

        $released = C\find(
            $events->value,
            $e ==> $e is JobReleasedAfterException,
        ) as JobReleasedAfterException;
        self::assertSame(10, $released->backoff);
    }

    public async function testJobRunsIfAppIsNotInMaintenanceMode(
    ): Awaitable<void> {
        $maintenanceFlags = new Ref(vec[false, true]);
        $maintenanceModeChecker = () ==> {
            $flags = $maintenanceFlags->value;
            if ($flags === vec[]) throw new LoopBreakerException();
            $maintenanceFlags->value = Vec\drop($flags, 1);
            return $flags[0];
        };
        $firstJob = new WorkerFakeJob(async $job ==> {
            $job->attempts++;
        });
        $secondJob = new WorkerFakeJob(async $job ==> {
            $job->attempts++;
        });
        list($worker, $_events) = self::worker($maintenanceModeChecker);

        $thrown = false;
        try {
            await self::daemon(
                $worker,
                dict['queue' => vec[$firstJob, $secondJob]],
                new WorkerOptions('default', vec[], 128, null, 0, null),
            );
        } catch (LoopBreakerException $_) {
            $thrown = true;
        }

        self::assertTrue($thrown);
        self::assertSame(1, $firstJob->attempts);
        self::assertSame(0, $secondJob->attempts);
    }

    public async function testJobReleasedEventIsRaisedWhenJobReleasesItself(
    ): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        await $queue->push('worker.fake', 'release');

        await self::runNextJob(
            $queue,
            $worker,
            $events,
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertSame(1, (await $queue->status())['delayed']);
        self::assertSame(0, (await $queue->status())['failed']);
        self::assertSame(1, self::count($events, $e ==> $e is JobReleased));
    }

    public async function testWorkerStartingIsDispatched(): Awaitable<void> {
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 3, null);
        $workerOptions->stopWhenEmpty = true;
        list($worker, $events) = self::worker();
        $firstJob = new WorkerFakeJob();
        $secondJob = new WorkerFakeJob();

        await self::daemon(
            $worker,
            dict['queue' => vec[$firstJob, $secondJob]],
            $workerOptions,
        );

        self::assertTrue($firstJob->fired);
        self::assertTrue($secondJob->fired);
        self::assertSame(1, self::count($events, $e ==> $e is WorkerStarting));
    }

    public async function testWorkerIdleIsDispatched(): Awaitable<void> {
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 3, null);
        $workerOptions->stopWhenEmpty = true;
        list($worker, $events) = self::worker();

        await self::daemon($worker, dict['queue' => vec[]], $workerOptions);

        self::assertSame(1, self::count($events, $e ==> $e is WorkerIdle));
        $idle = C\find($events->value, $e ==> $e is WorkerIdle) as WorkerIdle;
        self::assertSame('default', $idle->connectionName);
        self::assertSame('queue', $idle->queue);
        self::assertTrue($idle->workerOptions->stopWhenEmpty);
    }

    public async function testWorkerStoppingIsDispatched(): Awaitable<void> {
        $workerOptions =
            new WorkerOptions('default', vec[], 128, null, 3, null);
        $workerOptions->stopWhenEmpty = true;
        list($worker, $events) = self::worker();
        $firstJob = new WorkerFakeJob();
        $secondJob = new WorkerFakeJob();

        await self::daemon(
            $worker,
            dict['queue' => vec[$firstJob, $secondJob]],
            $workerOptions,
        );

        self::assertTrue($firstJob->fired);
        self::assertTrue($secondJob->fired);
        $stopping = self::stopping($events);
        self::assertSame(0, $stopping->status);
        self::assertTrue($stopping->workerOptions?->stopWhenEmpty);
        self::assertSame(WorkerStopReason::QueueEmpty, $stopping->reason);
        self::assertSame(2, $stopping->jobsProcessed);
        self::assertNotNull($stopping->lastJobProcessedAt);
        self::assertGreaterThan(0, $stopping->memoryUsage ?? 0);
        self::assertSame('default', $stopping->connectionName);
        self::assertSame('queue', $stopping->queue);
    }

    public async function testJobReleasedEvent(): Awaitable<void> {
        list($queue, $worker, $events) = await self::jobQueue();
        $id = await $queue->push('worker.fake', 'throw');

        await self::runNextJob(
            $queue,
            $worker,
            $events,
            self::options(null, vec[10]),
        );

        self::assertSame(
            1,
            self::count($events, $e ==> $e is JobReleasedAfterException),
        );
        $released = C\find(
            $events->value,
            $e ==> $e is JobReleasedAfterException,
        ) as JobReleasedAfterException;
        self::assertSame('database', $released->connectionName);
        self::assertSame($id, $released->job['id']);
        self::assertSame(10, $released->backoff);
        self::assertSame('throw', $released->exception?->getMessage());
    }

    // A worker recording its events, outside maintenance mode unless
    // $isDownForMaintenance says otherwise.
    private static function worker(
        ?(function(): bool) $isDownForMaintenance = null,
    ): (Worker, Ref<vec<WorkerEvent>>) {
        $events = new Dispatcher<WorkerEvent>();
        $observed = new Ref<vec<WorkerEvent>>(vec[]);
        $events->listen(async $event ==> {
            $observed->value[] = $event;
        });
        return tuple(
            new Worker(
                $isDownForMaintenance ?? () ==> false,
                async ($_connection, $_queue) ==> false,
                async ($_connection, $_queue) ==> null,
                $events,
            ),
            $observed,
        );
    }

    private static function daemon(
        Worker $worker,
        dict<string, vec<WorkerFakeJob>> $queues,
        WorkerOptions $options,
    ): Awaitable<int> {
        return $worker->daemon(
            'default',
            \HH\Lib\Dict\map($queues, $jobs ==> self::lane($jobs)),
            $options,
            () ==> true,
            async $milliseconds ==> {
                await \HH\Asio\usleep($milliseconds * 1000);
            },
        );
    }

    // A queue callback that fires the next fake job, as Laravel's fake
    // connection pops it.
    private static function lane(vec<WorkerFakeJob> $jobs): ProcessQueuedJob {
        $pending = new Ref($jobs);
        return async () ==> {
            $job = C\first($pending->value);
            if ($job is null) return false;
            $pending->value = Vec\drop($pending->value, 1);
            await $job->fire();
            return true;
        };
    }

    // A job queue in an in-memory SQLite database whose worker.fake job
    // succeeds, throws, or releases itself as its payload says, with a
    // worker recording the delivery events.
    private static async function jobQueue(
    ): Awaitable<(JobQueue, Worker, Ref<vec<WorkerEvent>>)> {
        $db = await \App\connect(null, ':memory:');
        await Migrator::run($db, \App\migrations($db->dialect()));
        $queue = new JobQueue($db, null, null, null, 'queue');
        $queue->manage(
            'worker.fake',
            async ($_attempt, $payload) ==> {
                if ($payload === 'release') throw new ReleaseJob(10);
                if ($payload !== 'success')
                    throw new \RuntimeException('throw');
            },
            $payload ==> {
                if ($payload === 'throw-with-tries')
                    return shape('tries' => 10);
                if ($payload === 'throw-with-backoff')
                    return shape('backoff' => vec[10]);
                return shape();
            },
        );
        list($worker, $events) = self::worker();
        return tuple($queue, $worker, $events);
    }

    // Runs the next job and returns the exception it rethrew, which
    // Laravel's worker hands to the exception handler instead.
    private static async function runNextJob(
        JobQueue $queue,
        Worker $worker,
        Ref<vec<WorkerEvent>> $observed,
        WorkerOptions $options,
    ): Awaitable<?\Throwable> {
        // Delivery events are recorded alongside the worker's own.
        $events = new Dispatcher<WorkerEvent>();
        $events->listen(async $event ==> {
            $observed->value[] = $event;
        });
        try {
            await $worker->runNextJob(
                'database',
                dict['queue' => () ==> $queue->workOne($events)],
                $options,
                null,
                async $_ ==> {},
            );
        } catch (\RuntimeException $reported) {
            return $reported;
        }
        return null;
    }

    private static function options(
        ?int $maxTries,
        vec<int> $backoff,
    ): WorkerOptions {
        $options = new WorkerOptions('default', vec[], 128, null, 3, null);
        $options->maxTries = $maxTries;
        $options->backoff = $backoff;
        return $options;
    }

    private static function count(
        Ref<vec<WorkerEvent>> $events,
        (function(WorkerEvent): bool) $matches,
    ): int {
        return C\count(Vec\filter($events->value, $matches));
    }

    private static function stopping(
        Ref<vec<WorkerEvent>> $events,
    ): WorkerStopping {
        return C\find($events->value, $e ==> $e is WorkerStopping)
            as WorkerStopping;
    }
}

final class WorkerFakeJob {
    public bool $fired = false;
    public int $attempts = 0;

    public function __construct(
        private ?(function(WorkerFakeJob): Awaitable<void>) $callback = null,
    ) {}

    public async function fire(): Awaitable<void> {
        $this->fired = true;
        $callback = $this->callback;
        if ($callback is nonnull) await $callback($this);
    }
}

final class LoopBreakerException extends \RuntimeException {}

<<__EntryPoint>>
async function laravel_queue_queue_worker_test(): Awaitable<void> {
    await (new QueueWorkerTest())->run();
}
