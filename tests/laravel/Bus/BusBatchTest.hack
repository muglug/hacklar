namespace Hacklar\Test\Laravel\Bus;

use namespace HH\Lib\Vec;
use type HackCompat\Bus\{BatchCallbacks, BatchEvents};
use type Hacklar\{JobQueue, QueuedCommand};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\{
    Batch,
    BatchEvent,
    BatchFactory,
    ChainedBatch,
    DatabaseBatchRepository,
    PendingBatch,
};
use type Illuminate\Bus\Events\{BatchCanceled, BatchFinished, BatchStarted};
use type Illuminate\Container\Container;
use type Illuminate\Support\Testing\Fakes\{EventFake, QueueFake};

/**
 * Port of laravel/framework tests/Bus/BusBatchTest.php.
 *
 * Each test runs a DatabaseBatchRepository over the job_batches migration
 * in an in-memory SQLite database. Laravel's queue Factory double becomes a
 * resolver that records the connection and queue it is asked for and
 * returns a JobQueue whose pushes a QueueFake captures, so the bulk()
 * expectations read the captured jobs. Jobs are bus commands
 * (Hacklar\QueuedCommand) where Laravel uses anonymous Batchable classes,
 * and the batch callbacks are names registered with
 * HackCompat\Bus\BatchCallbacks whose bodies count into static properties
 * where Laravel's closures write to $_SERVER. The event dispatcher is an
 * EventFake held by HackCompat\Bus\BatchEvents in the container. Batch
 * methods are async, and dates are DateTimeImmutable where Laravel uses
 * CarbonImmutable.
 *
 * Left out or changed:
 * - test_jobs_can_be_added_to_the_batch adds two jobs, not a closure as a
 *   third: Hack jobs are not closures.
 * - test_jobs_can_be_added_to_the_pending_batch_from_iterable: add() takes
 *   a vec, so there is no generator form.
 * - test_pending_batch_filters_out_falsy_jobs keeps the empty chain, the
 *   only falsy job a vec<BatchJob> can hold.
 * - test_failure_callbacks_execute_correctly drops the func_num_args()
 *   check; a BatchCallback always takes the batch and the exception.
 * - test_chained_closure_after_multiple_batches_is_properly_dispatched
 *   ends the chain with a job instead of a closure, and checks what the
 *   QueueFake captured instead of assertTrue(true).
 * - test_options_serialization_on_postgres and
 *   test_options_unserialize_on_postgres: options are stored as JSON on
 *   every driver (Laravel uses PHP serialize, base64-encoded on Postgres),
 *   so testOptionsRoundTripAsJson checks that store() and find() keep them.
 */
final class BusBatchTest extends TestCase {
    public static int $finallyCount = 0;
    public static int $progressCount = 0;
    public static int $thenCount = 0;
    public static int $catchCount = 0;
    public static ?Batch $finallyBatch = null;
    public static ?Batch $progressBatch = null;
    public static ?Batch $thenBatch = null;
    public static ?Batch $catchBatch = null;
    public static ?\Throwable $catchException = null;
    public static bool $failure1Invoked = false;
    public static bool $failure2Invoked = false;
    public static ?Batch $failure3Batch = null;
    public static ?\Throwable $failure3Exception = null;

    private vec<(?string, ?string)> $resolved = vec[];
    private ?QueueFake $fake = null;

    <<__Override>>
    protected function setUp(): void {
        Container::setInstance(new Container());
        self::$finallyCount = 0;
        self::$progressCount = 0;
        self::$thenCount = 0;
        self::$catchCount = 0;
        self::$finallyBatch = null;
        self::$progressBatch = null;
        self::$thenBatch = null;
        self::$catchBatch = null;
        self::$catchException = null;
        $this->resolved = vec[];
        $this->fake = null;
        BatchCallbacks::register(
            'BusBatchTest@progress',
            async ($batch, $_) ==> {
                self::$progressBatch = $batch;
                self::$progressCount++;
            },
        );
        BatchCallbacks::register('BusBatchTest@then', async ($batch, $_) ==> {
            self::$thenBatch = $batch;
            self::$thenCount++;
        });
        BatchCallbacks::register(
            'BusBatchTest@catch',
            async ($batch, $e) ==> {
                self::$catchBatch = $batch;
                self::$catchException = $e;
                self::$catchCount++;
            },
        );
        BatchCallbacks::register(
            'BusBatchTest@finally',
            async ($batch, $_) ==> {
                self::$finallyBatch = $batch;
                self::$finallyCount++;
            },
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
        BatchCallbacks::flush();
    }

    public async function testJobsCanBeAddedToTheBatch(): Awaitable<void> {
        $batch = await $this->createTestBatch();

        $job = self::job();
        $secondJob = self::job();

        $batch = (await $batch->add(vec[$job, $secondJob])) as nonnull;

        self::assertSame(
            vec[tuple('test-connection', 'test-queue')],
            $this->resolved,
        );
        $pushed = $this->fake()->jobs();
        self::assertCount(2, $pushed);
        foreach ($pushed as $record)
            self::assertSame($batch->id, $record['batch_id'] ?? null);
        self::assertEquals(2, $batch->totalJobs);
        self::assertEquals(2, $batch->pendingJobs);
        self::assertSame($batch->id, $job->batchId);
        self::assertInstanceOf(\DateTimeImmutable::class, $batch->createdAt);
    }

    public function testJobsCanBeAddedToPendingBatch(): void {
        $batch = new PendingBatch(new Container(), vec[]);
        self::assertCount(0, $batch->jobs);

        $batch->add(vec[self::job()]);
        self::assertCount(1, $batch->jobs);

        $batch->add(vec[self::job('another')]);
        self::assertCount(2, $batch->jobs);
    }

    public async function testProcessedJobsCanBeCalculated(): Awaitable<void> {
        $batch = await $this->createTestBatch();

        $batch->totalJobs = 10;
        $batch->pendingJobs = 4;

        self::assertEquals(6, $batch->processedJobs());
        self::assertEquals(60, $batch->progress());
    }

    public async function testSuccessfulJobsCanBeRecorded(): Awaitable<void> {
        $batch = await $this->createTestBatch();

        $batch = (await $batch->add(vec[self::job(), self::job()])) as nonnull;
        self::assertEquals(2, $batch->pendingJobs);

        await $batch->recordSuccessfulJob('test-id');
        await $batch->recordSuccessfulJob('test-id');

        self::assertInstanceOf(Batch::class, self::$finallyBatch);
        self::assertInstanceOf(Batch::class, self::$progressBatch);
        self::assertInstanceOf(Batch::class, self::$thenBatch);

        $batch = (await $batch->fresh()) as nonnull;
        self::assertEquals(0, $batch->pendingJobs);
        self::assertTrue($batch->finished());
        self::assertEquals(1, self::$finallyCount);
        self::assertEquals(2, self::$progressCount);
        self::assertEquals(1, self::$thenCount);
    }

    public async function testBatchFinishedEventIsDispatched(
    ): Awaitable<void> {
        $events = self::fakeEvents();

        $batch = await $this->createTestBatch();
        $batch = (await $batch->add(vec[self::job()])) as nonnull;

        await $batch->recordSuccessfulJob('test-id');

        $events->assertDispatchedOnce<BatchStarted>();
        $events->assertDispatched<BatchStarted>(
            $event ==> $event->batch === $batch,
        );
        $events->assertDispatchedOnce<BatchFinished>();
        $events->assertDispatched<BatchFinished>(
            $event ==> $event->batch->id === $batch->id &&
                $event->batch->finished() &&
                $event->batch->pendingJobs === 0,
        );
    }

    public async function testBatchStartedEventIsDispatched(): Awaitable<void> {
        $events = self::fakeEvents();

        $batch = await $this->createTestBatch();
        $batch = (await $batch->add(vec[self::job(), self::job()])) as nonnull;

        await $batch->recordSuccessfulJob('test-id-1');
        await $batch->recordSuccessfulJob('test-id-2');

        $events->assertDispatchedOnce<BatchStarted>();
        $events->assertDispatched<BatchStarted>(
            $event ==> $event->batch === $batch,
        );
        $events->assertDispatchedOnce<BatchFinished>();
    }

    public async function testBatchStartedEventIsDispatchedWhenFirstJobFails(
    ): Awaitable<void> {
        $events = self::fakeEvents();

        $batch = await $this->createTestBatch(true);
        $batch = (await $batch->add(vec[self::job(), self::job()])) as nonnull;

        await $batch->recordFailedJob(
            'test-id-1',
            new \RuntimeException('Something went wrong.'),
        );
        await $batch->recordFailedJob(
            'test-id-2',
            new \RuntimeException('Something else went wrong.'),
        );

        $events->assertDispatchedOnce<BatchStarted>();
        $events->assertDispatched<BatchStarted>(
            $event ==> $event->batch === $batch,
        );
    }

    public async function testFailedJobsCanBeRecordedWhileNotAllowingFailures(
    ): Awaitable<void> {
        $batch = await $this->createTestBatch(false);

        $batch = (await $batch->add(vec[self::job(), self::job()])) as nonnull;
        self::assertEquals(2, $batch->pendingJobs);

        await $batch->recordFailedJob(
            'test-id',
            new \RuntimeException('Something went wrong.'),
        );
        await $batch->recordFailedJob(
            'test-id',
            new \RuntimeException('Something else went wrong.'),
        );

        self::assertInstanceOf(Batch::class, self::$finallyBatch);
        self::assertNull(self::$thenBatch);

        $batch = (await $batch->fresh()) as nonnull;
        self::assertEquals(2, $batch->pendingJobs);
        self::assertEquals(2, $batch->failedJobs);
        self::assertTrue($batch->finished());
        self::assertTrue($batch->cancelled());
        self::assertEquals(1, self::$finallyCount);
        self::assertEquals(0, self::$progressCount);
        self::assertEquals(1, self::$catchCount);
        self::assertSame(
            'Something went wrong.',
            (self::$catchException as nonnull)->getMessage(),
        );
    }

    public async function testFailedJobsCanBeRecordedWhileAllowingFailures(
    ): Awaitable<void> {
        $batch = await $this->createTestBatch(true);

        $batch = (await $batch->add(vec[self::job(), self::job()])) as nonnull;
        self::assertEquals(2, $batch->pendingJobs);

        await $batch->recordFailedJob(
            'test-id',
            new \RuntimeException('Something went wrong.'),
        );
        await $batch->recordFailedJob(
            'test-id',
            new \RuntimeException('Something else went wrong.'),
        );

        // While allowing failures this batch never actually completes...
        self::assertNull(self::$thenBatch);

        $batch = (await $batch->fresh()) as nonnull;
        self::assertEquals(2, $batch->pendingJobs);
        self::assertEquals(2, $batch->failedJobs);
        self::assertFalse($batch->finished());
        self::assertFalse($batch->cancelled());
        self::assertEquals(1, self::$catchCount);
        self::assertEquals(2, self::$progressCount);
        self::assertSame(
            'Something went wrong.',
            (self::$catchException as nonnull)->getMessage(),
        );
    }

    public function testPendingBatchFiltersOutFalsyJobs(): void {
        $job = self::job();
        $secondJob = self::job('second');

        $batch =
            new PendingBatch(new Container(), vec[$job, vec[], $secondJob]);

        self::assertCount(2, $batch->jobs);
        self::assertContains($job, $batch->jobs);
        self::assertContains($secondJob, $batch->jobs);
    }

    public async function testFailureCallbacksExecuteCorrectly(
    ): Awaitable<void> {
        BatchCallbacks::register('BusBatchTest@failure1', async ($_, $_) ==> {
            self::$failure1Invoked = true;
        });
        BatchCallbacks::register('BusBatchTest@failure2', async ($_, $_) ==> {
            self::$failure2Invoked = true;
        });
        BatchCallbacks::register(
            'BusBatchTest@failure3',
            async ($batch, $e) ==> {
                self::$failure3Batch = $batch;
                self::$failure3Exception = $e;
            },
        );

        $repository = await $this->repository();

        $pendingBatch = (new PendingBatch(new Container(), vec[]))
            ->allowFailures(vec[
                'BusBatchTest@failure1',
                'BusBatchTest@failure2',
                'BusBatchTest@failure3',
            ])
            ->onConnection('test-connection')
            ->onQueue('test-queue');

        $batch = await $repository->store($pendingBatch);

        $batch = (await $batch->add(vec[self::job()])) as nonnull;

        self::$failure1Invoked = false;
        self::$failure2Invoked = false;
        self::$failure3Batch = null;
        self::$failure3Exception = null;

        await $batch->recordFailedJob(
            'test-id',
            new \RuntimeException('Comprehensive callback test.'),
        );

        self::assertTrue(self::$failure1Invoked);
        self::assertTrue(self::$failure2Invoked);
        self::assertInstanceOf(Batch::class, self::$failure3Batch);
        self::assertSame(
            'Comprehensive callback test.',
            (self::$failure3Exception as nonnull)->getMessage(),
        );
        self::assertSame($batch->id, (self::$failure3Batch as nonnull)->id);
        self::assertSame(
            Batch::class,
            \get_class(self::$failure3Batch as nonnull),
        );
        self::assertSame(
            \RuntimeException::class,
            \get_class(self::$failure3Exception as nonnull),
        );
    }

    public async function testBatchCanBeCancelled(): Awaitable<void> {
        $batch = await $this->createTestBatch();

        await $batch->cancel();

        $batch = (await $batch->fresh()) as nonnull;

        self::assertTrue($batch->cancelled());
    }

    public async function testBatchCancelledEventIsDispatched(
    ): Awaitable<void> {
        $events = self::fakeEvents();

        $batch = await $this->createTestBatch();

        $exception = new \RuntimeException('Something went wrong.');

        await $batch->cancel($exception);

        $events->assertDispatchedOnce<BatchCanceled>();
        $events->assertDispatched<BatchCanceled>(
            $event ==> $event->batch->id === $batch->id &&
                $event->batch->cancelled() &&
                $event->exception === $exception,
        );
    }

    public async function testBatchCanBeDeleted(): Awaitable<void> {
        $batch = await $this->createTestBatch();

        await $batch->delete();

        self::assertNull(await $batch->fresh());
    }

    public async function testBatchStateCanBeInspected(): Awaitable<void> {
        $batch = await $this->createTestBatch();

        self::assertFalse($batch->finished());
        $batch->finishedAt = new \DateTimeImmutable();
        self::assertTrue($batch->finished());

        $batch->options['progress'] = vec[];
        self::assertFalse($batch->hasProgressCallbacks());
        $batch->options['progress'] = vec[1];
        self::assertTrue($batch->hasProgressCallbacks());

        $batch->options['then'] = vec[];
        self::assertFalse($batch->hasThenCallbacks());
        $batch->options['then'] = vec[1];
        self::assertTrue($batch->hasThenCallbacks());

        self::assertFalse($batch->allowsFailures());
        $batch->options['allowFailures'] = true;
        self::assertTrue($batch->allowsFailures());

        self::assertFalse($batch->hasFailures());
        $batch->failedJobs = 1;
        self::assertTrue($batch->hasFailures());

        $batch->options['catch'] = vec[];
        self::assertFalse($batch->hasCatchCallbacks());
        $batch->options['catch'] = vec[1];
        self::assertTrue($batch->hasCatchCallbacks());

        self::assertFalse($batch->cancelled());
        $batch->cancelledAt = new \DateTimeImmutable();
        self::assertTrue($batch->cancelled());

        self::assertTrue(\json_encode($batch) is string);
    }

    public async function testChainCanBeAddedToBatch(): Awaitable<void> {
        $batch = await $this->createTestBatch();

        $chainHeadJob = self::job('head');
        $secondJob = self::job('second');
        $thirdJob = self::job('third');

        $batch = (
            await $batch->add(vec[vec[$chainHeadJob, $secondJob, $thirdJob]])
        ) as nonnull;

        self::assertSame(
            vec[tuple('test-connection', 'test-queue')],
            $this->resolved,
        );
        $pushed = $this->fake()->jobs();
        self::assertCount(1, $pushed);
        self::assertSame('head', $pushed[0]['payload']);
        self::assertSame(
            vec['second', 'third'],
            Vec\map($pushed[0]['chain'] ?? vec[], $entry ==> $entry['payload']),
        );
        self::assertSame($secondJob->serialize(), $chainHeadJob->chained[0]);
        self::assertSame($thirdJob->serialize(), $chainHeadJob->chained[1]);

        self::assertEquals(3, $batch->totalJobs);
        self::assertEquals(3, $batch->pendingJobs);
        self::assertSame('test-queue', $chainHeadJob->chainQueue);
        self::assertSame($batch->id, $chainHeadJob->batchId);
        self::assertSame($batch->id, $secondJob->batchId);
        self::assertSame($batch->id, $thirdJob->batchId);
        self::assertInstanceOf(\DateTimeImmutable::class, $batch->createdAt);
    }

    public async function testChainedJobsInBatchPreserveTheirQueueWhenBatchHasNoQueue(
    ): Awaitable<void> {
        $repository = await $this->repository();

        // Create a batch WITHOUT onQueue — this is the key difference
        $pendingBatch = (new PendingBatch(new Container(), vec[]))
            ->onConnection('test-connection');

        $batch = await $repository->store($pendingBatch);

        $firstJob = self::job('first')->onQueue('custom-queue');
        $secondJob = self::job('second')->onQueue('custom-queue');

        await $batch->add(vec[vec[$firstJob, $secondJob]]);

        self::assertSame(vec[tuple('test-connection', null)], $this->resolved);

        // Both jobs had ->onQueue('custom-queue') set before batching.
        self::assertSame('custom-queue', $secondJob->queue);
        self::assertSame('custom-queue', $firstJob->queue);
    }

    public async function testChainedClosureAfterMultipleBatchesIsProperlyDispatched(
    ): Awaitable<void> {
        $queue = $this->queueFor(await $this->connection());
        $bus = new \Illuminate\Bus\Dispatcher(
            ($_connection, $_queue) ==> $queue,
            null,
            Container::getInstance(),
        );

        await $bus->chain(vec[
            $bus->batch(vec[self::job()])->name('Batch 1'),
            $bus->batch(vec[self::job()])->name('Batch 2'),
            self::job('after'),
        ])
            ->dispatch();

        $this->fake()->assertPushedWithChain(
            ChainedBatch::JOB,
            vec[ChainedBatch::JOB, 'job'],
        );
    }

    public async function testOptionsRoundTripAsJson(): Awaitable<void> {
        $repository = await $this->repository();
        $pendingBatch = (new PendingBatch(new Container(), vec[]))
            ->onQueue('test-queue')
            ->withOption('numbers', vec[1, 2]);

        $batch = await $repository->store($pendingBatch);
        $found = (await $repository->find($batch->id)) as nonnull;

        self::assertEquals($pendingBatch->options, $found->options);
    }

    private async function createTestBatch(
        bool $allowFailures = false,
    ): Awaitable<Batch> {
        $repository = await $this->repository();

        $pendingBatch = (new PendingBatch(new Container(), vec[]))
            ->progress('BusBatchTest@progress')
            ->then('BusBatchTest@then')
            ->catch('BusBatchTest@catch')
            ->finally('BusBatchTest@finally')
            ->allowFailures($allowFailures)
            ->onConnection('test-connection')
            ->onQueue('test-queue');

        return await $repository->store($pendingBatch);
    }

    // The repository over a fresh job_batches table, whose batches push to
    // the recording resolver.
    private async function repository(): Awaitable<DatabaseBatchRepository> {
        $db = await $this->connection();
        return new DatabaseBatchRepository(
            new BatchFactory(($connection, $queue) ==> {
                $this->resolved[] = tuple($connection, $queue);
                return $this->queueFor($db);
            }),
            $db,
            'job_batches',
        );
    }

    private function queueFor(\Illuminate\Database\Connection $db): JobQueue {
        $queue = new JobQueue($db);
        $this->fake = new QueueFake($queue);
        return $queue;
    }

    private async function connection(
    ): Awaitable<\Illuminate\Database\Connection> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        foreach (\App\Migrations\m_052_job_batches($db->dialect()) as $sql)
            await $db->execute($sql);
        return $db;
    }

    private function fake(): QueueFake {
        return $this->fake as nonnull;
    }

    private static function fakeEvents(): EventFake<BatchEvent> {
        $events = new EventFake<BatchEvent>();
        Container::getInstance()->instance<BatchEvents>(
            new BatchEvents($events),
        );
        return $events;
    }

    private static function job(string $payload = ''): QueuedCommand {
        return new QueuedCommand(shape('name' => 'job', 'payload' => $payload));
    }
}

<<__EntryPoint>>
async function laravel_bus_batch_test(): Awaitable<void> {
    await (new BusBatchTest())->run();
}
