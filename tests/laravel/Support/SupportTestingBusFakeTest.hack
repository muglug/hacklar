namespace Hacklar\Test\Laravel\Support;

use namespace HH\Lib\{C, Vec};
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\BatchJob;
use type Illuminate\Support\Testing\Fakes\{
    BatchRepositoryFake,
    BusFake,
    PendingBatchFake,
};

/**
 * Port of laravel/framework tests/Support/SupportTestingBusFakeTest.php.
 *
 * Commands are QueuedCommands named by their job name (the stubs' class
 * names become job names), so assertions take the name and filters
 * receive the command; OtherBusJobStub's id is its payload. Dispatching is
 * awaited. Failed assertions throw invariant violations rather than
 * ExpectationFailedException. The fake needs no dispatcher while every
 * command is faked; testDispatchedFakingOnlyGivenJobs checks that an
 * unfaked command goes to the dispatcher by giving it none.
 * testAssertChained compares expected QueuedCommands where Laravel takes
 * job objects or typed closures; testCanSerializeAndRestoreCommands
 * checks the JSON round trip, as a QueuedCommand has no serialization
 * hooks to change its value.
 * Left out: the cases that check calls on a Mockery double of the real
 * dispatcher (testDispatchingAfterResponsesCanBeToggledOnTheFake,
 * testAssertDispatchedWithIgnoreClass, testDispatchedFakingOnlyGivenJobs,
 * (testAssertDispatchedWithIgnoreCallback is kept without the double),
 * testDispatchAfterResponseWithHandler), the closure-typed assertions
 * (testAssertDispatchedWithClosure, testAssertDispatchedAfterResponseClosure,
 * testAssertDispatchedSyncClosure, testAssertNotDispatchedWithClosure,
 * testAssertNotDispatchedAfterResponseClosure,
 * testAssertNotDispatchedSyncClosure and
 * testCanAssertJobsOnPendingBatchFakeWithClosures, which
 * pick the command class from the closure's parameter type by
 * reflection), testAssertDispatchedWithArrayOfProperties (property
 * matching by reflection). The *TimesWithCallbackFunction cases pass the
 * job name and the filter after the count, where Laravel reads the class
 * from the closure's parameter type. testCanAssertJobsOnPendingBatchFake
 * matches the batched jobs by truth tests on their payloads, where
 * Laravel compares serialized job objects. dispatchNow() takes a closure,
 * so testAssertDispatchedNow asserts a dispatched 'Closure' and
 * testAssertDispatchedTimesWithCallbackFunction dispatches its second job
 * synchronously.
 */
final class SupportTestingBusFakeTest extends TestCase {
    private BusFake $fake;

    public function __construct() {
        $this->fake = new BusFake();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->fake = new BusFake();
    }

    public async function testItUsesCustomBusRepository(): Awaitable<void> {
        $busRepository = new BatchRepositoryFake();

        $fake = new BusFake(null, vec[], $busRepository);

        self::assertNull(await $fake->findBatch('non-existent-batch'));

        $batch = await $fake->batch(vec[])->dispatch();

        self::assertSame($batch, await $fake->findBatch($batch->id));
        self::assertSame($batch, await $busRepository->find($batch->id));
    }

    public async function testAssertDispatched(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatched(BUS_JOB_STUB),
            'The expected [BusJobStub] job was not dispatched.',
        );

        await $this->fake->dispatch(bus_job_stub());

        $this->fake->assertDispatched(BUS_JOB_STUB);
    }

    public async function testAssertDispatchedAfterResponse(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedAfterResponse(BUS_JOB_STUB),
            'The expected [BusJobStub] job was not dispatched after sending the response.',
        );

        await $this->fake->dispatchAfterResponse(bus_job_stub());

        $this->fake->assertDispatchedAfterResponse(BUS_JOB_STUB);
    }

    public async function testAssertDispatchedSync(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedSync(BUS_JOB_STUB),
            'The expected [BusJobStub] job was not dispatched synchronously.',
        );

        await $this->fake->dispatch(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedSync(BUS_JOB_STUB),
            'The expected [BusJobStub] job was not dispatched synchronously.',
        );

        await $this->fake->dispatchSync(bus_job_stub());

        $this->fake->assertDispatchedSync(BUS_JOB_STUB);
    }

    public async function testAssertDispatchedWithCallbackInt(
    ): Awaitable<void> {
        await $this->fake->dispatch(bus_job_stub());
        await $this->fake->dispatch(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatched(BUS_JOB_STUB, 1),
            'The expected [BusJobStub] job was pushed 2 times instead of 1 time.',
        );

        $this->fake->assertDispatched(BUS_JOB_STUB, 2);
    }

    public async function testAssertDispatchedWithCallbackFunction(
    ): Awaitable<void> {
        await $this->fake->dispatch(other_bus_job_stub());
        await $this->fake->dispatch(other_bus_job_stub(1));

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatched(
                OTHER_BUS_JOB_STUB,
                $job ==> other_bus_job_id($job) === 0,
            ),
            'The expected [OtherBusJobStub] job was not dispatched.',
        );

        $this->fake->assertDispatched(
            OTHER_BUS_JOB_STUB,
            $job ==> other_bus_job_id($job) is null,
        );

        $this->fake->assertDispatched(
            OTHER_BUS_JOB_STUB,
            $job ==> other_bus_job_id($job) === 1,
        );
    }

    public async function testAssertDispatchedOnce(): Awaitable<void> {
        await $this->fake->dispatch(bus_job_stub());
        await $this->fake->dispatch(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedOnce(BUS_JOB_STUB),
            'The expected [BusJobStub] job was pushed 2 times instead of 1 time.',
        );

        $this->fake->assertDispatchedTimes(BUS_JOB_STUB, 2);
    }

    public async function testAssertDispatchedTimes(): Awaitable<void> {
        await $this->fake->dispatch(bus_job_stub());
        await $this->fake->dispatch(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedTimes(BUS_JOB_STUB, 1),
            'The expected [BusJobStub] job was pushed 2 times instead of 1 time.',
        );

        $this->fake->assertDispatchedTimes(BUS_JOB_STUB, 2);
    }

    public async function testAssertDispatchedSyncTimes(): Awaitable<void> {
        await $this->fake->dispatchSync(bus_job_stub());
        await $this->fake->dispatchSync(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedSyncTimes(BUS_JOB_STUB, 1),
            'The expected [BusJobStub] job was synchronously pushed 2 times instead of 1 time.',
        );

        $this->fake->assertDispatchedSyncTimes(BUS_JOB_STUB, 2);
    }

    public async function testAssertNotDispatched(): Awaitable<void> {
        $this->fake->assertNotDispatched(BUS_JOB_STUB);

        await $this->fake->dispatch(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNotDispatched(BUS_JOB_STUB),
            'The unexpected [BusJobStub] job was dispatched.',
        );
    }

    public async function testAssertNotDispatchedAfterResponse(
    ): Awaitable<void> {
        $this->fake->assertNotDispatchedAfterResponse(BUS_JOB_STUB);

        await $this->fake->dispatchAfterResponse(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNotDispatchedAfterResponse(BUS_JOB_STUB),
            'The unexpected [BusJobStub] job was dispatched after sending the response.',
        );
    }

    public async function testAssertNotDispatchedSync(): Awaitable<void> {
        $this->fake->assertNotDispatchedSync(BUS_JOB_STUB);

        await $this->fake->dispatchSync(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNotDispatchedSync(BUS_JOB_STUB),
            'The unexpected [BusJobStub] job was dispatched synchronously.',
        );
    }

    public async function testAssertNothingDispatched(): Awaitable<void> {
        $this->fake->assertNothingDispatched();

        await $this->fake->dispatch(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingDispatched(),
            "The following jobs were dispatched unexpectedly:\n\n- BusJobStub\n",
        );
    }

    public async function testAssertNothingDispatchedWithSyncDispatch(
    ): Awaitable<void> {
        $this->fake->assertNothingDispatched();

        await $this->fake->dispatchSync(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingDispatched(),
            "The following jobs were dispatched unexpectedly:\n\n- BusJobStub\n",
        );
    }

    public async function testAssertNothingDispatchedWithAfterResponseDispatch(
    ): Awaitable<void> {
        $this->fake->assertNothingDispatched();

        await $this->fake->dispatchAfterResponse(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingDispatched(),
            "The following jobs were dispatched unexpectedly:\n\n- BusJobStub\n",
        );
    }

    public function testAssertNothingChained(): void {
        $this->fake->assertNothingChained();
    }

    public async function testAssertNothingChainedFails(): Awaitable<void> {
        await $this->fake->chain(vec[chained_job_stub()])->dispatch();

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingDispatched(),
            "The following jobs were dispatched unexpectedly:\n\n- ChainedJobStub\n",
        );
    }

    public async function testDispatchedFakingOnlyGivenJobs(): Awaitable<void> {
        $fake = new BusFake(null, vec[BUS_JOB_STUB]);

        await $fake->dispatch(bus_job_stub());
        await self::assertThrowsAsync(
            \LogicException::class,
            () ==> $fake->dispatch(other_bus_job_stub()),
        );

        $fake->assertDispatchedTimes(BUS_JOB_STUB, 1);
        $fake->assertNotDispatched(OTHER_BUS_JOB_STUB);
    }

    public async function testAssertNothingBatched(): Awaitable<void> {
        $this->fake->assertNothingBatched();

        await $this->fake->batch(vec[bus_job_stub()])->dispatch();

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingBatched(),
            "The following batched jobs were dispatched unexpectedly:\n\n- BusJobStub\n",
        );
    }

    public function testAssertNothingPlacedPasses(): void {
        $this->fake->assertNothingPlaced();
    }

    public async function testAssertNothingPlacedWhenJobBatched(
    ): Awaitable<void> {
        await $this->fake->batch(vec[bus_job_stub()])->dispatch();

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingPlaced(),
        );
    }

    public async function testAssertNothingPlacedWhenJobDispatched(
    ): Awaitable<void> {
        await $this->fake->dispatch(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingPlaced(),
        );
    }

    public async function testAssertNothingPlacedWhenJobChained(
    ): Awaitable<void> {
        await $this->fake->chain(vec[chained_job_stub()])->dispatch();

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingPlaced(),
        );
    }

    public async function testAssertNothingPlacedWhenJobDispatchedNow(
    ): Awaitable<void> {
        await $this->fake->dispatchNow(async () ==> null);

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingPlaced(),
        );
    }

    public async function testFindBatch(): Awaitable<void> {
        self::assertNull(await $this->fake->findBatch('non-existent-batch'));

        $batch = await $this->fake->batch(vec[])->dispatch();

        self::assertSame($batch, await $this->fake->findBatch($batch->id));
    }

    public async function testBatchesCanBeCancelled(): Awaitable<void> {
        $batch = await $this->fake->batch(vec[])->dispatch();

        self::assertFalse($batch->cancelled());

        await $batch->cancel();

        $batch = await $this->fake->findBatch($batch->id);
        self::assertTrue($batch?->cancelled() ?? false);
    }

    public async function testDispatchFakeBatch(): Awaitable<void> {
        $batch = await $this->fake->dispatchFakeBatch('my fake job batch');

        self::assertSame('my fake job batch', $batch->name);
        $this->fake->assertBatchCount(1);
    }

    public async function testAssertChained(): Awaitable<void> {
        await $this->fake->chain(vec[chained_job_stub()])->dispatch();

        $this->fake->assertChained(vec['ChainedJobStub']);

        await $this->fake
            ->chain(vec[chained_job_stub(), other_bus_job_stub()])
            ->dispatch();

        $this->fake->assertChained(vec['ChainedJobStub', OTHER_BUS_JOB_STUB]);

        await $this->fake
            ->chain(vec[
                chained_job_stub(),
                $this->fake
                    ->batch(vec[other_bus_job_stub(), other_bus_job_stub()]),
                chained_job_stub(),
            ])
            ->dispatch();

        $this->fake->assertChained(vec[
            'ChainedJobStub',
            $this->fake->chainedBatch($batch ==> C\count($batch->jobs) === 2),
            'ChainedJobStub',
        ]);

        $this->fake->assertChained(vec[
            chained_job_stub(),
            $this->fake->chainedBatch($batch ==> C\count($batch->jobs) === 2),
            chained_job_stub(),
        ]);

        await $this->fake
            ->chain(vec[
                $this->fake
                    ->batch(vec[other_bus_job_stub(), other_bus_job_stub()]),
                chained_job_stub(),
                chained_job_stub(),
            ])
            ->dispatch();

        $this->fake->assertChained(vec[
            $this->fake->chainedBatch($batch ==> C\count($batch->jobs) === 2),
            'ChainedJobStub',
            'ChainedJobStub',
        ]);

        // Laravel's typed closures; here the expected commands themselves.
        await $this->fake
            ->chain(vec[
                other_bus_job_stub(123),
                other_bus_job_stub(456),
            ])
            ->dispatch();

        $this->fake->assertChained(vec[
            other_bus_job_stub(123),
            other_bus_job_stub(456),
        ]);

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertChained(vec[
                other_bus_job_stub(123),
                other_bus_job_stub(789),
            ]),
            'The expected chain was not dispatched.',
        );
    }

    public async function testAssertDispatchedWithoutChain(): Awaitable<void> {
        await $this->fake->dispatch(bus_job_stub());
        await $this->fake
            ->chain(vec[other_bus_job_stub(), chained_job_stub()])
            ->dispatch();

        $this->fake->assertDispatchedWithoutChain(BUS_JOB_STUB);
        self::assertThrows(
            \HH\InvariantException::class,
            () ==>
                $this->fake->assertDispatchedWithoutChain(OTHER_BUS_JOB_STUB),
            'The expected chain was not dispatched.',
        );
    }

    // Laravel's except() with a callback, without the Mockery dispatcher:
    // the excepted command reaches the (missing) dispatcher.
    public async function testAssertDispatchedWithIgnoreCallback(
    ): Awaitable<void> {
        $fake = (new BusFake())->except(
            $command ==> other_bus_job_id($command) === 1,
        );

        await $fake->dispatch(bus_job_stub());
        await $fake->dispatch(other_bus_job_stub());
        await self::assertThrowsAsync(
            \LogicException::class,
            () ==> $fake->dispatch(other_bus_job_stub(1)),
        );

        $fake->assertDispatchedTimes(BUS_JOB_STUB, 1);
        $fake->assertDispatchedTimes(OTHER_BUS_JOB_STUB, 1);
    }

    public async function testCanSerializeAndRestoreCommands(
    ): Awaitable<void> {
        $serializing = (new BusFake())->serializeAndRestore();
        $job = other_bus_job_stub(7)->onQueue('high');

        await $this->fake->dispatch($job);
        await $serializing->dispatch($job);
        await $serializing->dispatchSync($job);
        await $serializing->dispatchAfterResponse($job);

        self::assertSame($job, $this->fake->dispatched(OTHER_BUS_JOB_STUB)[0]);
        $restored = $serializing->dispatched(OTHER_BUS_JOB_STUB)[0];
        self::assertNotSame($job, $restored);
        self::assertSame(7, other_bus_job_id($restored));
        self::assertSame('high', ($restored as QueuedCommand)->queue);
        $serializing->assertDispatchedSync(
            OTHER_BUS_JOB_STUB,
            $command ==> $command !== $job && other_bus_job_id($command) === 7,
        );
        $serializing->assertDispatchedAfterResponse(
            OTHER_BUS_JOB_STUB,
            $command ==> $command !== $job,
        );
    }

    public async function testAssertDispatchedNow(): Awaitable<void> {
        await $this->fake->dispatchNow(async () ==> null);

        $this->fake->assertDispatched('Closure');
    }

    public async function testAssertDispatchedAfterResponseWithCallbackInt(
    ): Awaitable<void> {
        await $this->fake->dispatchAfterResponse(bus_job_stub());
        await $this->fake->dispatchAfterResponse(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedAfterResponse(BUS_JOB_STUB, 1),
            'The expected [BusJobStub] job was pushed 2 times instead of 1 time.',
        );

        $this->fake->assertDispatchedAfterResponse(BUS_JOB_STUB, 2);
    }

    public async function testAssertDispatchedSyncWithCallbackInt(
    ): Awaitable<void> {
        await $this->fake->dispatchSync(bus_job_stub());
        await $this->fake->dispatchSync(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedSync(BUS_JOB_STUB, 1),
            'The expected [BusJobStub] job was synchronously pushed 2 times instead of 1 time.',
        );

        $this->fake->assertDispatchedSync(BUS_JOB_STUB, 2);
    }

    public async function testAssertDispatchedAfterResponseWithCallbackFunction(
    ): Awaitable<void> {
        await $this->fake->dispatchAfterResponse(other_bus_job_stub());
        await $this->fake->dispatchAfterResponse(other_bus_job_stub(1));

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedAfterResponse(
                OTHER_BUS_JOB_STUB,
                $job ==> other_bus_job_id($job) === 0,
            ),
            'The expected [OtherBusJobStub] job was not dispatched after sending the response.',
        );

        $this->fake->assertDispatchedAfterResponse(
            OTHER_BUS_JOB_STUB,
            $job ==> other_bus_job_id($job) is null,
        );
        $this->fake->assertDispatchedAfterResponse(
            OTHER_BUS_JOB_STUB,
            $job ==> other_bus_job_id($job) === 1,
        );
    }

    public async function testAssertDispatchedSyncWithCallbackFunction(
    ): Awaitable<void> {
        await $this->fake->dispatchSync(other_bus_job_stub());
        await $this->fake->dispatchSync(other_bus_job_stub(1));

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedSync(
                OTHER_BUS_JOB_STUB,
                $job ==> other_bus_job_id($job) === 0,
            ),
            'The expected [OtherBusJobStub] job was not dispatched synchronously.',
        );

        $this->fake->assertDispatchedSync(
            OTHER_BUS_JOB_STUB,
            $job ==> other_bus_job_id($job) is null,
        );
        $this->fake->assertDispatchedSync(
            OTHER_BUS_JOB_STUB,
            $job ==> other_bus_job_id($job) === 1,
        );
    }

    public async function testAssertDispatchedTimesWithCallbackFunction(
    ): Awaitable<void> {
        await $this->fake->dispatch(other_bus_job_stub(0));
        await $this->fake->dispatchSync(other_bus_job_stub(1));
        await $this->fake->dispatchAfterResponse(other_bus_job_stub(1));

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedTimes(
                OTHER_BUS_JOB_STUB,
                2,
                $job ==> other_bus_job_id($job) === 0,
            ),
            'The expected [OtherBusJobStub] job was pushed 1 time instead of 2 times.',
        );

        $this->fake->assertDispatchedTimes(
            OTHER_BUS_JOB_STUB,
            1,
            $job ==> other_bus_job_id($job) === 0,
        );
        $this->fake->assertDispatchedTimes(
            OTHER_BUS_JOB_STUB,
            2,
            $job ==> other_bus_job_id($job) === 1,
        );
    }

    public async function testAssertDispatchedSyncTimesWithCallbackFunction(
    ): Awaitable<void> {
        await $this->fake->dispatchSync(other_bus_job_stub(0));
        await $this->fake->dispatchSync(other_bus_job_stub(1));
        await $this->fake->dispatchSync(other_bus_job_stub(1));

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedSyncTimes(
                OTHER_BUS_JOB_STUB,
                2,
                $job ==> other_bus_job_id($job) === 0,
            ),
            'The expected [OtherBusJobStub] job was synchronously pushed 1 time instead of 2 times.',
        );

        $this->fake->assertDispatchedSyncTimes(
            OTHER_BUS_JOB_STUB,
            1,
            $job ==> other_bus_job_id($job) === 0,
        );
        $this->fake->assertDispatchedSyncTimes(
            OTHER_BUS_JOB_STUB,
            2,
            $job ==> other_bus_job_id($job) === 1,
        );
    }

    public async function testAssertDispatchedAfterResponseTimes(
    ): Awaitable<void> {
        await $this->fake->dispatchAfterResponse(bus_job_stub());
        await $this->fake->dispatchAfterResponse(bus_job_stub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake
                ->assertDispatchedAfterResponseTimes(BUS_JOB_STUB, 1),
            'The expected [BusJobStub] job was pushed 2 times instead of 1 time.',
        );

        $this->fake->assertDispatchedAfterResponseTimes(BUS_JOB_STUB, 2);
    }

    public async function testAssertDispatchedAfterResponseTimesWithCallbackFunction(
    ): Awaitable<void> {
        await $this->fake->dispatchAfterResponse(other_bus_job_stub(0));
        await $this->fake->dispatchAfterResponse(other_bus_job_stub(1));
        await $this->fake->dispatchAfterResponse(other_bus_job_stub(1));

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedAfterResponseTimes(
                OTHER_BUS_JOB_STUB,
                2,
                $job ==> other_bus_job_id($job) === 0,
            ),
            'The expected [OtherBusJobStub] job was pushed 1 time instead of 2 times.',
        );

        $this->fake->assertDispatchedAfterResponseTimes(
            OTHER_BUS_JOB_STUB,
            1,
            $job ==> other_bus_job_id($job) === 0,
        );
        $this->fake->assertDispatchedAfterResponseTimes(
            OTHER_BUS_JOB_STUB,
            2,
            $job ==> other_bus_job_id($job) === 1,
        );
    }

    public async function testCancelledBatchesHaveImmutableCancelledAtTimestamp(
    ): Awaitable<void> {
        $batch = await $this->fake->batch(vec[])->dispatch();
        await $batch->cancel();

        self::assertTrue($batch->cancelledAt is \DateTimeImmutable);
    }

    public async function testFinishedBatchesHaveImmutableFinishedAtTimestamp(
    ): Awaitable<void> {
        $repository = new BatchRepositoryFake();
        $fake = new BusFake(null, vec[], $repository);
        $batch = await $fake->batch(vec[])->dispatch();
        await $repository->markAsFinished($batch->id);

        self::assertTrue($batch->finishedAt is \DateTimeImmutable);
    }

    public async function testIncrementFailedJobsInFakeBatch(
    ): Awaitable<void> {
        $this->fake->assertNothingBatched();
        $batch = await $this->fake->dispatchFakeBatch('my fake job batch');
        $this->fake->assertBatchCount(1);
        self::assertSame('my fake job batch', $batch->name);
        self::assertSame(0, $batch->totalJobs);

        await $batch->incrementFailedJobs($batch->id);

        self::assertSame(0, $batch->failedJobs);
        self::assertSame(0, $batch->pendingJobs);
    }

    public async function testDecrementPendingJobsInFakeBatch(
    ): Awaitable<void> {
        $this->fake->assertNothingBatched();
        $batch = await $this->fake->dispatchFakeBatch('my fake job batch');
        $this->fake->assertBatchCount(1);
        self::assertSame('my fake job batch', $batch->name);
        self::assertSame(0, $batch->totalJobs);

        await $batch->decrementPendingJobs($batch->id);

        self::assertSame(0, $batch->failedJobs);
        self::assertSame(0, $batch->pendingJobs);
    }

    public async function testCanSerializeAndRestoreCommandsInBatch(
    ): Awaitable<void> {
        $serializing = (new BusFake())->serializeAndRestore();
        $hello = (PendingBatchFake $batch) ==> C\count($batch->jobs) === 1 &&
            batch_job_value($batch->jobs[0]) === 'hello';

        await $this->fake->batch(vec[serialization_job('hello')])->dispatch();
        $this->fake->assertBatched($hello);

        await $serializing->batch(vec[serialization_job('hello')])->dispatch();
        $serializing->assertBatched($hello);
    }

    public async function testCanAssertJobsOnPendingBatchFake(
    ): Awaitable<void> {
        await $this->fake
            ->batch(vec[
                serialization_job('foo'),
                serialization_job('bar'),
                serialization_job('baz'),
            ])
            ->dispatch();

        $jobs = (vec<string> $values) ==> (PendingBatchFake $batch) ==>
            $batch->hasJobs(Vec\map(
                $values,
                $value ==> (BatchJob $job) ==> batch_job_value($job) === $value,
            ));

        $this->fake->assertBatched($jobs(vec['foo', 'bar', 'baz']));
        $this->fake->assertBatched(vec[
            SERIALIZATION_JOB,
            SERIALIZATION_JOB,
            SERIALIZATION_JOB,
        ]);

        foreach (
            vec[
                vec['baz', 'foo', 'bar'],
                vec['foo', 'baaar', 'baz'],
                vec['foo', 'baz'],
                vec['foo', 'bar', 'baz', 'qux'],
            ] as $values
        ) {
            self::assertThrows(
                \HH\InvariantException::class,
                () ==> $this->fake->assertBatched($jobs($values)),
                'The expected batch was not dispatched.',
            );
        }
    }
}

const string BUS_JOB_STUB = 'BusJobStub';
const string OTHER_BUS_JOB_STUB = 'OtherBusJobStub';

function bus_job_stub(): QueuedCommand {
    return new QueuedCommand(shape('name' => BUS_JOB_STUB, 'payload' => ''));
}

function other_bus_job_stub(?int $id = null): QueuedCommand {
    return new QueuedCommand(shape(
        'name' => OTHER_BUS_JOB_STUB,
        'payload' => $id is null ? '' : (string)$id,
    ));
}

function other_bus_job_id(mixed $job): ?int {
    if (!($job is QueuedCommand)) return null;
    $payload = $job->entry['payload'];
    return $payload === '' ? null : (int)$payload;
}

const string SERIALIZATION_JOB = 'BusFakeJobWithSerialization';

function serialization_job(string $value): QueuedCommand {
    return new QueuedCommand(
        shape('name' => SERIALIZATION_JOB, 'payload' => $value),
    );
}

function batch_job_value(BatchJob $job): ?string {
    return $job is QueuedCommand ? $job->entry['payload'] : null;
}

function chained_job_stub(): QueuedCommand {
    return
        new QueuedCommand(shape('name' => 'ChainedJobStub', 'payload' => ''));
}

<<__EntryPoint>>
async function laravel_support_testing_bus_fake_test(): Awaitable<void> {
    await (new SupportTestingBusFakeTest())->run();
}
