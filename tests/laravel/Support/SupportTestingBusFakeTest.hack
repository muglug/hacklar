namespace Hacklar\Test\Laravel\Support;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Testing\Fakes\{BatchRepositoryFake, BusFake};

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
 * Left out: the cases that check calls on a Mockery double of the real
 * dispatcher (testDispatchingAfterResponsesCanBeToggledOnTheFake,
 * testAssertDispatchedWithIgnoreClass, testDispatchedFakingOnlyGivenJobs,
 * testAssertDispatchedWithIgnoreCallback,
 * testDispatchAfterResponseWithHandler), the closure-typed assertions
 * (testAssertDispatchedWithClosure and the other *Closure cases, which
 * pick the command class from the closure's parameter type by
 * reflection), testAssertDispatchedWithArrayOfProperties (property
 * matching by reflection), testCanSerializeAndRestoreCommands*,
 * testAssertChained (chain properties of PHP job objects), the fake batch
 * timestamp and job counter cases, and the PendingBatchFake job
 * assertions.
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

function chained_job_stub(): QueuedCommand {
    return
        new QueuedCommand(shape('name' => 'ChainedJobStub', 'payload' => ''));
}

<<__EntryPoint>>
async function laravel_support_testing_bus_fake_test(): Awaitable<void> {
    await (new SupportTestingBusFakeTest())->run();
}
