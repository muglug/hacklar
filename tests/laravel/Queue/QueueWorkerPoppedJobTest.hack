namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Hacklar\JobPolicy;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{
    MaxAttemptsExceededException,
    TimeoutExceededException,
    NullQueue,
    Worker,
    WorkerEvent,
    WorkerOptions,
};
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobPopped,
    JobPopping,
    JobProcessed,
    JobProcessing,
    JobReleasedAfterException,
    JobTimedOut,
    WorkerStopping,
};
use type Illuminate\Queue\Jobs\{Job, SyncJob};
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of the job-object cases of laravel/framework
 * tests/Queue/QueueWorkerTest.php, which QueueWorkerTest leaves out.
 *
 * These drive Laravel's popped-job path: runNextJobOn pops a job from a
 * driver queue (Laravel's runNextJob resolves the connection from the
 * manager) and process runs it through the worker's fireUsing callback,
 * since a Hack job has no fire(). A fake connection pops SyncJob objects
 * whose JobPolicy carries their tries, backoff and retry window; a job
 * only marks release, delete and fail, so the cases read those marks.
 * Exceptions reach reportUsing's callback where Laravel reports them to
 * the exception handler, and shouldStopRetriesUsing stands in for the
 * handler's shouldStopRetries.
 *
 * A job that runs past its cooperative deadline throws
 * TimeoutExceededException, which process handles as Laravel's SIGALRM
 * handler does.
 *
 * Left out: the crash-marker cases (countCrashesAsExceptions is not in a
 * Hack job's payload), testJobIsNotReleasedIfItHasExpired and
 * testJobIsFailedIfItHasAlreadyExpired (a policy's retry window is
 * counted from now, so it cannot already have passed), and the
 * interruptible and timeout-handler cases (HHVM cannot raise SIGALRM
 * inside a running job).
 */
final class QueueWorkerPoppedJobTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Worker::popUsing('myworker', null);
        Worker::killUsing(null);
        Worker::reportUsing(null);
        Worker::$killOnTimeout = true;
    }

    public async function testJobCanBeFired(): Awaitable<void> {
        list($worker, $events, $fired) = self::worker();
        $job = self::job('job');
        $connection = new WorkerTestConnection(dict['queue' => vec[$job]]);

        await $worker->runNextJobOn(
            $connection,
            'queue',
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertSame(vec['job'], $fired->value);
        self::assertSame(1, self::count($events, $e ==> $e is JobPopping));
        self::assertSame(1, self::count($events, $e ==> $e is JobPopped));
        self::assertSame(1, self::count($events, $e ==> $e is JobProcessing));
        self::assertSame(1, self::count($events, $e ==> $e is JobProcessed));
    }

    public async function testJobCanBeFiredBasedOnPriority(): Awaitable<void> {
        list($worker, $_events, $fired) = self::worker();
        $connection = new WorkerTestConnection(dict[
            'high' => vec[self::job('high.1'), self::job('high.2')],
            'low' => vec[self::job('low.1')],
        ]);

        for ($i = 0; $i < 3; $i++)
            await $worker->runNextJobOn(
                $connection,
                'high,low',
                new WorkerOptions('default', vec[], 128, null, 3, null),
            );

        self::assertSame(vec['high.1', 'high.2', 'low.1'], $fired->value);
    }

    public async function testExceptionIsReportedIfConnectionThrowsExceptionOnJobPop(
    ): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        $reported = self::reported();

        await $worker->runNextJobOn(
            new WorkerTestConnection(dict[], true),
            'queue',
            self::options(null, vec[], 0),
        );

        self::assertSame(vec['pop failed'], $reported->value);
    }

    public async function testJobIsReleasedOnException(): Awaitable<void> {
        list($worker, $events, $_fired) = self::worker();
        $job = self::job('throw', shape('tries' => 5));

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $worker->process(
                'default',
                $job,
                self::options(null, vec[10], 0),
            ),
            'throw',
        );

        self::assertTrue($job->isReleased());
        self::assertSame(10, $job->releaseDelay);
        self::assertFalse($job->hasFailed());
        self::assertSame(
            1,
            self::count($events, $e ==> $e is JobExceptionOccurred),
        );
        $released = C\find(
            $events->value,
            $e ==> $e is JobReleasedAfterException,
        ) as JobReleasedAfterException;
        self::assertSame(10, $released->backoff);
    }

    public async function testJobAttemptedEventIsDispatched(): Awaitable<void> {
        list($worker, $events, $_fired) = self::worker();

        await $worker->process(
            'default',
            self::job('job'),
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        $attempted = C\find($events->value, $e ==> $e is JobAttempted)
            as JobAttempted;
        self::assertTrue($attempted->successful());
        self::assertNotNull($attempted->duration);
    }

    public async function testJobIsFailedIfExceptionHandlerSaysItShouldntRetry(
    ): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        $worker->shouldStopRetriesUsing($_ ==> true);
        $job = self::job('throw', shape('tries' => 5));

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $worker->process(
                'default',
                $job,
                new WorkerOptions('default', vec[], 128, null, 3, null),
            ),
        );

        self::assertTrue($job->hasFailed());
        self::assertFalse($job->isReleased());
    }

    public async function testJobExceptionsCanBeReportedUsingCustomCallback(
    ): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        $reported = self::reported();
        $connection = new WorkerTestConnection(dict[
            'queue' => vec[
                self::job('throw', shape('tries' => 5)),
            ],
        ]);

        await $worker->runNextJobOn(
            $connection,
            'queue',
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertSame(vec['throw'], $reported->value);
    }

    public async function testJobIsNotReleasedIfItHasExceededMaxAttempts(
    ): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        $job = self::job('throw', shape('tries' => 1));

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $worker->process(
                'default',
                $job,
                new WorkerOptions('default', vec[], 128, null, 3, null),
            ),
        );

        self::assertTrue($job->hasFailed());
        self::assertFalse($job->isReleased());
        self::assertSame('throw', $job->failedWith?->getMessage());
    }

    public async function testJobIsFailedIfItHasAlreadyExceededMaxAttempts(
    ): Awaitable<void> {
        list($worker, $events, $fired) = self::worker();
        $job = self::job('job', shape('tries' => 1), 2);

        await self::assertThrowsAsync(
            MaxAttemptsExceededException::class,
            () ==> $worker->process(
                'default',
                $job,
                new WorkerOptions('default', vec[], 128, null, 3, null),
            ),
        );

        self::assertSame(vec[], $fired->value);
        self::assertTrue($job->hasFailed());
        self::assertTrue($job->failedWith is MaxAttemptsExceededException);
        self::assertSame(
            1,
            self::count($events, $e ==> $e is JobExceptionOccurred),
        );
    }

    public async function testJobBasedMaxRetries(): Awaitable<void> {
        list($worker, $_events, $fired) = self::worker();
        $job = self::job('job', shape('tries' => 10), 2);

        await $worker->process('default', $job, self::options(1, vec[], 0));

        self::assertSame(vec['job'], $fired->value);
        self::assertFalse($job->hasFailed());
    }

    public async function testJobBasedFailedDelay(): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        $job = self::job('throw', shape('tries' => 3, 'backoff' => vec[10]));

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $worker->process(
                'default',
                $job,
                new WorkerOptions('default', vec[], 128, null, 3, null),
            ),
        );

        self::assertSame(10, $job->releaseDelay);
    }

    public async function testJobBackoffFollowsTheAttempt(): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        $job =
            self::job('throw', shape('tries' => 5, 'backoff' => vec[5, 20]), 3);

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $worker->process(
                'default',
                $job,
                new WorkerOptions('default', vec[], 128, null, 3, null),
            ),
        );

        self::assertSame(20, $job->releaseDelay);
    }

    public async function testJobDoesNotFireIfDeleted(): Awaitable<void> {
        list($worker, $events, $fired) = self::worker();
        $job = self::job('job');
        $job->delete();

        await $worker->process(
            'default',
            $job,
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertSame(vec[], $fired->value);
        self::assertSame(1, self::count($events, $e ==> $e is JobProcessed));
    }

    public async function testWorkerPicksJobUsingCustomCallbacks(
    ): Awaitable<void> {
        list($worker, $_events, $fired) = self::worker();
        $connection = new WorkerTestConnection(dict[
            'default' => vec[self::job('default')],
            'custom' => vec[self::job('custom')],
        ]);
        await $worker->runNextJobOn(
            $connection,
            'default',
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );
        await $worker->runNextJobOn(
            $connection,
            'default',
            self::options(null, vec[], 0),
        );
        self::assertSame(vec['default'], $fired->value);

        list($worker2, $_events2, $fired2) = self::worker();
        $connection = new WorkerTestConnection(dict[
            'default' => vec[self::job('default')],
            'custom' => vec[self::job('custom')],
        ]);
        $worker2->setName('myworker');
        Worker::popUsing('myworker', ($pop, $_queue) ==> $pop('custom'));

        await $worker2->runNextJobOn(
            $connection,
            'default',
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );
        await $worker2->runNextJobOn(
            $connection,
            'default',
            self::options(null, vec[], 0),
        );

        self::assertSame(vec['custom'], $fired2->value);
    }

    public async function testWorkerCanBeKilledUsingCustomCallback(
    ): Awaitable<void> {
        list($worker, $events, $_fired) = self::worker();
        Worker::killUsing((int $status) ==> {
            throw new \RuntimeException('Killed with status ['.$status.'].');
        });

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $worker->kill(124),
            'Killed with status [124].',
        );
        self::assertSame(1, self::count($events, $e ==> $e is WorkerStopping));
    }

    public async function testWorkerStopsWithLostConnectionReason(
    ): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        self::reported();
        $connection = new WorkerTestConnection(dict[
            'queue' => vec[
                self::job('lost', shape('tries' => 5)),
            ],
        ]);

        await $worker->runNextJobOn(
            $connection,
            'queue',
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertTrue($worker->lostConnection);
    }

    public async function testWorkerDoesNotStopOnLostConnectionWhenDisabled(
    ): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        self::reported();
        Worker::$stopOnLostConnection = false;
        $connection = new WorkerTestConnection(dict[
            'queue' => vec[
                self::job('lost', shape('tries' => 5)),
            ],
        ]);

        try {
            await $worker->runNextJobOn(
                $connection,
                'queue',
                new WorkerOptions('default', vec[], 128, null, 3, null),
            );
        } finally {
            Worker::$stopOnLostConnection = true;
        }

        self::assertFalse($worker->lostConnection);
    }

    public async function testTimedOutJobFailsAndKillsTheWorker(
    ): Awaitable<void> {
        list($worker, $events, $_fired) = self::worker();
        $killed = new Ref<vec<int>>(vec[]);
        Worker::killUsing((int $status) ==> {
            $killed->value[] = $status;
        });
        $job = self::job(
            'timeout',
            shape(
                'tries' => 5,
                'fail_on_timeout' => true,
                'timeout_ms' => 1000,
            ),
        );

        await $worker->process(
            'default',
            $job,
            new WorkerOptions('default', vec[], 128, null, 3, null),
        );

        self::assertTrue($job->hasFailed());
        self::assertTrue($job->failedWith is TimeoutExceededException);
        self::assertSame(vec[Worker::EXIT_ERROR], $killed->value);
        $timedOut = C\find($events->value, $e ==> $e is JobTimedOut)
            as JobTimedOut;
        self::assertSame(1.0, $timedOut->timeout);
    }

    public async function testTimedOutJobIsReleasedWhenNotKilled(
    ): Awaitable<void> {
        list($worker, $_events, $_fired) = self::worker();
        Worker::$killOnTimeout = false;
        $job = self::job('timeout', shape('tries' => 5));

        try {
            await self::assertThrowsAsync(
                TimeoutExceededException::class,
                () ==> $worker->process(
                    'default',
                    $job,
                    new WorkerOptions('default', vec[], 128, null, 3, null),
                ),
            );
        } finally {
            Worker::$killOnTimeout = true;
        }

        self::assertFalse($job->hasFailed());
        self::assertTrue($job->isReleased());
    }

    // A worker recording its events whose fireUsing callback records the
    // job names it ran and throws for "throw" and "lost" jobs.
    private static function worker(
    ): (Worker, Ref<vec<WorkerEvent>>, Ref<vec<string>>) {
        $events = new Dispatcher<WorkerEvent>();
        $observed = new Ref<vec<WorkerEvent>>(vec[]);
        $events->listen(async $event ==> {
            $observed->value[] = $event;
        });
        $fired = new Ref<vec<string>>(vec[]);
        $worker = new Worker(
            () ==> false,
            async ($_connection, $_queue) ==> false,
            async ($_connection, $_queue) ==> null,
            $events,
        );
        $worker->fireUsing(async $job ==> {
            if ($job->getName() === 'throw')
                throw new \RuntimeException('throw');
            if ($job->getName() === 'timeout')
                throw TimeoutExceededException::forJob($job);
            if ($job->getName() === 'lost')
                throw new \RuntimeException('server has gone away');
            $fired->value[] = $job->getName();
        });
        return tuple($worker, $observed, $fired);
    }

    private static function reported(): Ref<vec<string>> {
        $reported = new Ref<vec<string>>(vec[]);
        Worker::reportUsing(($e, $_job) ==> {
            $reported->value[] = $e->getMessage();
        });
        return $reported;
    }

    private static function job(
        string $name,
        \Hacklar\JobOptions $policy = shape(),
        int $attempts = 1,
    ): Job {
        return new SyncJob(
            \HH\Lib\SecureRandom\string(16, "0123456789abcdef"),
            $name,
            'queue',
            $attempts,
            'default',
            null,
            null,
            new JobPolicy($policy),
        );
    }

    private static function options(
        ?int $maxTries,
        vec<int> $backoff,
        num $sleep,
    ): WorkerOptions {
        $options = new WorkerOptions('default', vec[], 128, null, 3, null);
        $options->maxTries = $maxTries;
        $options->backoff = $backoff;
        $options->sleep = $sleep;
        return $options;
    }

    private static function count(
        Ref<vec<WorkerEvent>> $events,
        (function(WorkerEvent): bool) $matches,
    ): int {
        return C\count(Vec\filter($events->value, $matches));
    }
}

// A driver queue that pops the given jobs from each named queue, or fails
// every pop.
final class WorkerTestConnection extends \Illuminate\Queue\Queue {
    public function __construct(
        private dict<string, vec<Job>> $jobs,
        private bool $fails = false,
    ) {
        $this->connectionName = 'default';
    }

    <<__Override>>
    public async function pop(?string $queue = null): Awaitable<?Job> {
        if ($this->fails) throw new \RuntimeException('pop failed');
        $name = $queue ?? 'default';
        $pending = $this->jobs[$name] ?? vec[];
        $job = C\first($pending);
        if ($job is nonnull) $this->jobs[$name] = Vec\drop($pending, 1);
        return $job;
    }

    public function outbox(): \Hacklar\QueueOutbox {
        return (new NullQueue())->outbox();
    }

    <<__Override>>
    public function newJob(
        \Hacklar\QueueJob $_reserved,
        string $_name,
        string $_queue,
        string $_connection,
        ?\Hacklar\QueuedCommand $_command,
        ?\Hacklar\JobPolicy $_policy,
    ): Job {
        throw new \LogicException('The test connection pops prepared jobs');
    }

    public async function publish(
        string $_id,
        string $_name,
        string $_payload,
        int $_at,
    ): Awaitable<void> {}

    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        return null;
    }

    public async function finish(
        \Hacklar\QueueJob $_job,
        ?int $_resumeAt,
    ): Awaitable<void> {}

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        return
            shape('ready' => 0, 'delayed' => 0, 'reserved' => 0, 'failed' => 0);
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        return vec[];
    }

    public async function retry(string $_id): Awaitable<bool> {
        return false;
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_worker_popped_job_test(): Awaitable<void> {
    await (new QueueWorkerPoppedJobTest())->run();
}
