namespace Hacklar\Test\Laravel\Bus;

use type HackCompat\Bus\{BatchCallbacks, BatchEvents};
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\{
    Batch,
    BatchEvent,
    BatchFactory,
    BatchRepository,
    DatabaseBatchRepository,
    PendingBatch,
};
use type Illuminate\Bus\Events\BatchDispatched;
use type Illuminate\Container\Container;
use type Illuminate\Support\Testing\Fakes\{BatchRepositoryFake, EventFake};

/**
 * Port of laravel/framework tests/Bus/BusPendingBatchTest.php.
 *
 * Jobs are bus commands. Callbacks are names registered with
 * HackCompat\Bus\BatchCallbacks where Laravel takes closures and callables,
 * so allowFailures() keeps the registered names where Laravel keeps the
 * callables; "strlen", "trim" and the [$batch, 'failureCallbacks'] array
 * callable become registered names, and "invalid_function_name" an
 * unregistered one. The repository doubles become a BatchRepositoryFake,
 * whose stored BatchFake records add(); the deletion test runs a
 * DatabaseBatchRepository whose queue resolver throws while the jobs are
 * added. The event dispatcher is an EventFake held by
 * HackCompat\Bus\BatchEvents. dispatch() and its variants are async.
 *
 * Left out:
 * - test_it_throws_exception_if_batched_job_is_not_batchable and
 *   test_it_throws_an_exception_if_batched_job_contains_batch_with_nonbatchable_job:
 *   every BatchJob uses Batchable, so the types rule these out.
 * - test_it_can_batch_a_closure: Hack jobs are not closures.
 * - The non-string invalid callbacks (123, null, [], new stdClass) of
 *   test_allow_failures_registers_only_valid_callbacks and
 *   test_failure_callbacks_accessor_returns_registered_callbacks: the
 *   argument is typed bool|string|vec<string>.
 */
final class BusPendingBatchTest extends TestCase {
    public static bool $beforeCalled = false;

    <<__Override>>
    protected function setUp(): void {
        self::$beforeCalled = false;
        foreach (
            vec[
                'noop',
                'first',
                'second',
                'third',
                'fourth',
                'strlen',
                'trim',
            ] as $name
        )
            BatchCallbacks::register(
                'BusPendingBatchTest@'.$name,
                async ($_, $_) ==> {},
            );
        BatchCallbacks::register(
            'BusPendingBatchTest@before',
            async ($_, $_) ==> {
                self::$beforeCalled = true;
            },
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        BatchCallbacks::flush();
    }

    public async function testPendingBatchMayBeConfiguredAndDispatched(
    ): Awaitable<void> {
        $container = new Container();

        $eventDispatcher = self::fakeEvents($container);

        $pendingBatch = new PendingBatch($container, vec[self::job()]);

        $pendingBatch = $pendingBatch->before(self::callback('noop'))
            ->progress(self::callback('noop'))
            ->then(self::callback('noop'))
            ->catch(self::callback('noop'))
            ->allowFailures()
            ->onConnection('test-connection')
            ->onQueue('test-queue')
            ->withOption('extra-option', 123);

        self::assertSame('test-connection', $pendingBatch->connection());
        self::assertSame('test-queue', $pendingBatch->queue());
        self::assertCount(1, $pendingBatch->beforeCallbacks());
        self::assertCount(1, $pendingBatch->progressCallbacks());
        self::assertCount(1, $pendingBatch->thenCallbacks());
        self::assertCount(1, $pendingBatch->catchCallbacks());
        self::assertArrayHasKey('extra-option', $pendingBatch->options);
        self::assertSame(123, $pendingBatch->options['extra-option'] ?? null);

        $repository = new BatchRepositoryFake();
        $container->instance<BatchRepository>($repository);

        $batch = await $pendingBatch->dispatch();

        self::assertSame($batch, await $repository->find($batch->id));
        $eventDispatcher->assertDispatchedOnce<BatchDispatched>();
    }

    public async function testBatchIsDeletedFromStorageIfExceptionThrownDuringBatching(
    ): Awaitable<void> {
        $container = new Container();

        $pendingBatch = new PendingBatch($container, vec[self::job()]);

        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        foreach (\App\Migrations\m_052_job_batches($db->dialect()) as $sql)
            await $db->execute($sql);
        $repository = new DatabaseBatchRepository(
            new BatchFactory(($_connection, $_queue) ==> {
                throw new \RuntimeException('Failed to add jobs...');
            }),
            $db,
            'job_batches',
        );
        $container->instance<BatchRepository>($repository);

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $pendingBatch->dispatch(),
            'Failed to add jobs...',
        );

        self::assertEmpty(await $repository->get(10, null));
    }

    public async function testBatchIsDispatchedWhenDispatchifIsTrue(
    ): Awaitable<void> {
        $container = new Container();

        $eventDispatcher = self::fakeEvents($container);

        $pendingBatch = new PendingBatch($container, vec[self::job()]);

        $container->instance<BatchRepository>(new BatchRepositoryFake());

        $result = await $pendingBatch->dispatchIf(true);

        self::assertInstanceOf(Batch::class, $result);

        $eventDispatcher->assertDispatchedOnce<BatchDispatched>();
    }

    public async function testBatchIsNotDispatchedWhenDispatchifIsFalse(
    ): Awaitable<void> {
        $container = new Container();

        $eventDispatcher = self::fakeEvents($container);

        $pendingBatch = new PendingBatch($container, vec[self::job()]);

        $container->instance<BatchRepository>(new BatchRepositoryFake());

        $result = await $pendingBatch->dispatchIf(false);

        self::assertNull($result);

        $eventDispatcher->assertNothingDispatched();
    }

    public async function testBatchIsDispatchedWhenDispatchunlessIsFalse(
    ): Awaitable<void> {
        $container = new Container();

        $eventDispatcher = self::fakeEvents($container);

        $pendingBatch = new PendingBatch($container, vec[self::job()]);

        $container->instance<BatchRepository>(new BatchRepositoryFake());

        $result = await $pendingBatch->dispatchUnless(false);

        self::assertInstanceOf(Batch::class, $result);

        $eventDispatcher->assertDispatchedOnce<BatchDispatched>();
    }

    public async function testBatchIsNotDispatchedWhenDispatchunlessIsTrue(
    ): Awaitable<void> {
        $container = new Container();

        $eventDispatcher = self::fakeEvents($container);

        $pendingBatch = new PendingBatch($container, vec[self::job()]);

        $container->instance<BatchRepository>(new BatchRepositoryFake());

        $result = await $pendingBatch->dispatchUnless(true);

        self::assertNull($result);

        $eventDispatcher->assertNothingDispatched();
    }

    public async function testBatchBeforeEventIsCalled(): Awaitable<void> {
        $container = new Container();

        $eventDispatcher = self::fakeEvents($container);

        $pendingBatch = new PendingBatch($container, vec[self::job()]);

        $pendingBatch = $pendingBatch->before(self::callback('before'))
            ->onConnection('test-connection')
            ->onQueue('test-queue');

        $container->instance<BatchRepository>(new BatchRepositoryFake());

        await $pendingBatch->dispatch();

        self::assertTrue(self::$beforeCalled);

        $eventDispatcher->assertDispatchedOnce<BatchDispatched>();
    }

    public function testAllowFailuresWithBooleanTrueEnablesFailureTolerance(
    ): void {
        $batch = self::batch();

        $result = $batch->allowFailures(true);

        self::assertSame($batch, $result);
        self::assertTrue(($batch->options['allowFailures'] ?? null) as bool);
        self::assertEmpty($batch->failureCallbacks());
    }

    public function testAllowFailuresWithBooleanFalseDisablesFailureTolerance(
    ): void {
        $batch = self::batch();

        $result = $batch->allowFailures(false);

        self::assertSame($batch, $result);
        self::assertFalse(($batch->options['allowFailures'] ?? null) as bool);
        self::assertEmpty($batch->failureCallbacks());
    }

    public function testAllowFailuresWithSingleClosureRegistersCallback(
    ): void {
        $batch = self::batch();

        $result = $batch->allowFailures(self::callback('first'));

        self::assertSame($batch, $result);
        self::assertTrue(($batch->options['allowFailures'] ?? null) as bool);
        self::assertCount(1, $batch->failureCallbacks());
    }

    public function testAllowFailuresWithSingleCallableRegistersCallback(
    ): void {
        $batch = self::batch();

        $result = $batch->allowFailures(self::callback('strlen'));

        self::assertSame($batch, $result);
        self::assertTrue(($batch->options['allowFailures'] ?? null) as bool);
        self::assertCount(1, $batch->failureCallbacks());
    }

    public function testAllowFailuresWithArrayOfCallablesRegistersMultipleCallbacks(
    ): void {
        $batch = self::batch();

        $result = $batch->allowFailures(vec[
            self::callback('first'),
            self::callback('strlen'),
            self::callback('second'),
            self::callback('third'),
        ]);

        self::assertSame($batch, $result);
        self::assertTrue(($batch->options['allowFailures'] ?? null) as bool);
        self::assertCount(4, $batch->failureCallbacks());
    }

    public function testAllowFailuresRegistersOnlyValidCallbacks(): void {
        $batch = self::batch();

        $result = $batch->allowFailures(vec[
            // 3 valid
            self::callback('first'),
            self::callback('strlen'),
            self::callback('second'),
            // 1 invalid
            'invalid_function_name',
        ]);

        self::assertSame($batch, $result);
        self::assertTrue(($batch->options['allowFailures'] ?? null) as bool);
        self::assertCount(3, $batch->failureCallbacks());
    }

    public function testAllowFailuresWithEmptyArrayEnablesToleranceWithoutCallbacks(
    ): void {
        $batch = self::batch();

        $result = $batch->allowFailures(vec[]);

        self::assertSame($batch, $result);
        self::assertTrue(($batch->options['allowFailures'] ?? null) as bool);
        self::assertEmpty($batch->failureCallbacks());
    }

    public function testAllowFailuresIsChainable(): void {
        $batch = self::batch();

        self::assertSame($batch, $batch->allowFailures(true));
        self::assertSame($batch, $batch->allowFailures(false));
        self::assertSame(
            $batch,
            $batch->allowFailures(self::callback('first')),
        );
        self::assertSame(
            $batch,
            $batch->allowFailures(self::callback('strlen')),
        );
        self::assertSame(
            $batch,
            $batch->allowFailures(
                vec[self::callback('first'), self::callback('strlen')],
            ),
        );
        self::assertSame($batch, $batch->allowFailures(vec[]));
    }

    public function testFailureCallbacksAccessorReturnsRegisteredCallbacks(
    ): void {
        $batch = self::batch();

        self::assertEmpty($batch->failureCallbacks());

        $batch->allowFailures(self::callback('first'));

        self::assertCount(1, $batch->failureCallbacks());

        $freshBatch = self::batch();

        $freshBatch->allowFailures(
            vec[self::callback('strlen'), self::callback('second')],
        );

        self::assertCount(2, $freshBatch->failureCallbacks());

        $anotherBatch = self::batch();

        $anotherBatch->allowFailures(vec[
            self::callback('fourth'),
            self::callback('trim'),
            'invalid_function',
        ]);

        self::assertCount(2, $anotherBatch->failureCallbacks());
    }

    private static function batch(): PendingBatch {
        return new PendingBatch(new Container(), vec[self::job()]);
    }

    private static function callback(string $name): string {
        return 'BusPendingBatchTest@'.$name;
    }

    private static function fakeEvents(
        Container $container,
    ): EventFake<BatchEvent> {
        $events = new EventFake<BatchEvent>();
        $container->instance<BatchEvents>(new BatchEvents($events));
        return $events;
    }

    private static function job(): QueuedCommand {
        return new QueuedCommand(shape('name' => 'job', 'payload' => ''));
    }
}

<<__EntryPoint>>
async function laravel_bus_pending_batch_test(): Awaitable<void> {
    await (new BusPendingBatchTest())->run();
}
