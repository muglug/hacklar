namespace Hacklar\Test\Laravel\Bus;

use type HackCompat\Bus\{DebouncedJob, UniqueJob};
use type HackCompat\Queue\UniqueJobEvents;
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Bus\UniqueLock;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Bus\PendingDispatch;
use type Illuminate\Queue\Events\UniqueJobSkipped;
use type Illuminate\Log\Context\Repository as ContextRepository;
use type Illuminate\Support\Facades\{Bus, Context, Facade};

/**
 * Port of laravel/framework tests/Bus/BusPendingDispatchTest.php.
 *
 * Jobs are bus commands, and a pending dispatch is sent with dispatch()
 * rather than from its destructor, so PendingDispatchWithoutDestructor is
 * a plain PendingDispatch that is never sent. testAfterResponse sends the
 * job and checks that it was dispatched after the response, where Laravel
 * reads the protected property by reflection; testChain chains a bus
 * command, as there are no stdClass jobs. The unique and debounce cases
 * are Hack additions for dispatch(), which runs the lock steps of
 * Laravel's destructor for the HackCompat\Bus descriptors (covered upstream
 * in tests/Integration/Queue/UniqueJobTest and DebouncedJobTest).
 * Left out: testDynamicallyProxyMethods (__call; the job is reached
 * through getJob()).
 */
final class BusPendingDispatchTest extends TestCase {
    private QueuedCommand $job;
    private PendingDispatch $pendingDispatch;
    private Repository $cache;

    public function __construct() {
        $this->job = pending_dispatch_test_job();
        $this->pendingDispatch = new PendingDispatch($this->job);
        $this->cache = new Repository(new ArrayStore());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->job = pending_dispatch_test_job();
        $this->pendingDispatch = new PendingDispatch($this->job);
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

    public function testOnConnection(): void {
        $this->pendingDispatch->onConnection('test-connection');

        self::assertSame('test-connection', $this->job->connection);
    }

    public function testOnQueue(): void {
        $this->pendingDispatch->onQueue('test-queue');

        self::assertSame('test-queue', $this->job->queue);
    }

    public function testAllOnConnection(): void {
        $this->pendingDispatch->allOnConnection('test-connection');

        self::assertSame('test-connection', $this->job->connection);
        self::assertSame('test-connection', $this->job->chainConnection);
    }

    public function testAllOnQueue(): void {
        $this->pendingDispatch->allOnQueue('test-queue');

        self::assertSame('test-queue', $this->job->queue);
        self::assertSame('test-queue', $this->job->chainQueue);
    }

    public function testDelay(): void {
        $this->pendingDispatch->delay(60);

        self::assertSame(60, $this->job->delay);
    }

    public function testWithoutDelay(): void {
        $this->pendingDispatch->delay(60)->withoutDelay();

        self::assertSame(0, $this->job->delay);
    }

    public function testAfterCommit(): void {
        $this->pendingDispatch->afterCommit();

        self::assertTrue($this->job->afterCommit);
    }

    public function testBeforeCommit(): void {
        $this->pendingDispatch->beforeCommit();

        self::assertFalse($this->job->afterCommit);
    }

    public function testChain(): void {
        $chained = pending_dispatch_test_job('chained');
        $this->pendingDispatch->chain(vec[$chained]);

        self::assertSame(vec[$chained->serialize()], $this->job->chained);
    }

    public async function testAfterResponse(): Awaitable<void> {
        $bus = Bus::fake();
        await $this->pendingDispatch->afterResponse()->dispatch();

        $bus->assertDispatchedAfterResponse(PENDING_DISPATCH_TEST_JOB);
    }

    public function testGetJob(): void {
        self::assertSame($this->job, $this->pendingDispatch->getJob());
    }

    public function testWhenMethodOfConditionableTraitWithTrue(): void {
        $this->pendingDispatch
            ->when(
                true,
                ($pendingDispatch, $_) ==> $pendingDispatch->delay(300),
            );

        self::assertSame(300, $this->job->delay);
    }

    public function testWhenMethodOfConditionableTraitWithFalse(): void {
        $this->pendingDispatch->when(
            false,
            ($pendingDispatch, $_) ==> $pendingDispatch->delay(300),
        );

        self::assertNull($this->job->delay);
    }

    public function testUnlessMethodOfConditionableTraitWithTrue(): void {
        $this->pendingDispatch->unless(
            true,
            ($pendingDispatch, $_) ==> $pendingDispatch->delay(300),
        );

        self::assertNull($this->job->delay);
    }

    public function testUnlessMethodOfConditionableTraitWithFalse(): void {
        $this->pendingDispatch->unless(
            false,
            ($pendingDispatch, $_) ==> $pendingDispatch->delay(300),
        );

        self::assertSame(300, $this->job->delay);
    }

    public async function testUniqueJobsAreDispatchedOnceWhileLocked(
    ): Awaitable<void> {
        $bus = Bus::fake();
        $skipped = new Ref(0);
        $events = new Dispatcher<UniqueJobSkipped>();
        $events->listen(async $_event ==> {
            $skipped->value++;
            return null;
        });
        Container::getInstance()
            ->instance<UniqueJobEvents>(new UniqueJobEvents($events));

        $first = new UniqueJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 60);
        await (new PendingDispatch(pending_dispatch_test_job(), $first))
            ->dispatch();
        await (
            new PendingDispatch(
                pending_dispatch_test_job(),
                new UniqueJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 60),
            )
        )->dispatch();

        $bus->assertDispatchedTimes(PENDING_DISPATCH_TEST_JOB, 1);
        self::assertSame(1, $skipped->value);
        self::assertNotSame('', $first->uniqueLockOwner);

        await (new UniqueLock($this->cache))->release($first);
        await (
            new PendingDispatch(
                pending_dispatch_test_job(),
                new UniqueJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 60),
            )
        )->dispatch();

        $bus->assertDispatchedTimes(PENDING_DISPATCH_TEST_JOB, 2);
    }

    public async function testDebouncedJobsTakeTheDebounceDelayAndOwner(
    ): Awaitable<void> {
        $bus = Bus::fake();
        $job = pending_dispatch_test_job();

        await (
            new PendingDispatch(
                $job,
                null,
                new DebouncedJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 30),
            )
        )->dispatch();

        $bus->assertDispatched(PENDING_DISPATCH_TEST_JOB);
        self::assertSame(30, $job->delay);
        self::assertNotSame('', $job->debounceOwner);
    }

    public async function testDebouncedJobsKeepAnExplicitDelay(
    ): Awaitable<void> {
        Bus::fake();
        $job = pending_dispatch_test_job();

        await (
            new PendingDispatch(
                $job,
                null,
                new DebouncedJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 30),
            )
        )
            ->delay(5)
            ->dispatch();

        self::assertSame(5, $job->delay);
    }

    public async function testDebouncedJobsCannotAlsoBeUnique(
    ): Awaitable<void> {
        $bus = Bus::fake();
        $unique = new UniqueJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 60);

        await self::assertThrowsAsync(
            \LogicException::class,
            () ==> (
                new PendingDispatch(
                    pending_dispatch_test_job(),
                    $unique,
                    new DebouncedJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 30),
                )
            )->dispatch(),
            'A debounced job cannot also implement ShouldBeUnique.',
        );

        $bus->assertNothingDispatched();
        // The unique lock taken before the failure was released.
        self::assertTrue(
            await (new UniqueLock($this->cache))->acquire(
                new UniqueJob(PENDING_DISPATCH_TEST_JOB, 'id-1', 60),
            ),
        );
    }
}

const string PENDING_DISPATCH_TEST_JOB = 'PendingDispatchTestJob';

function pending_dispatch_test_job(string $payload = ''): QueuedCommand {
    return new QueuedCommand(shape(
        'name' => PENDING_DISPATCH_TEST_JOB,
        'payload' => $payload,
    ));
}

<<__EntryPoint>>
async function laravel_bus_pending_dispatch_test(): Awaitable<void> {
    await (new BusPendingDispatchTest())->run();
}
