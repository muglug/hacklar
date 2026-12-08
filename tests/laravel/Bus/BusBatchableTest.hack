namespace Hacklar\Test\Laravel\Bus;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\{BatchRepository, PendingBatch};
use type Illuminate\Container\Container;
use type Illuminate\Support\Testing\Fakes\{BatchFake, BatchRepositoryFake};

/**
 * Port of laravel/framework tests/Bus/BusBatchableTest.php.
 *
 * The anonymous Batchable classes are bus commands (Hacklar\QueuedCommand
 * uses the trait). The repository double is a BatchRepositoryFake holding
 * a stored batch, so batch() is checked against that batch rather than a
 * string. batch(), batching() and cancel() are async, and withFakeBatch()
 * takes its arguments positionally, since Hack has no named arguments.
 * Nothing is left out.
 */
final class BusBatchableTest extends TestCase {
    public async function testBatchMayBeRetrieved(): Awaitable<void> {
        $class = self::job();

        $container = new Container();
        Container::setInstance($container);

        $repository = new BatchRepositoryFake();
        $stored = await $repository->store(new PendingBatch($container, vec[]));
        $container->instance<BatchRepository>($repository);

        self::assertSame($class, $class->withBatchId($stored->id));
        self::assertSame($stored->id, $class->batchId);

        self::assertSame($stored, await $class->batch());

        Container::setInstance(null);
    }

    public async function testWithFakeBatchSetsAndReturnsFake(
    ): Awaitable<void> {
        $job = self::job();

        list($self, $batch) = $job->withFakeBatch(
            'test-batch-id',
            'test-batch-name',
            3,
            3,
            0,
            vec[],
            dict[],
        );

        self::assertSame($job, $self);
        self::assertInstanceOf(BatchFake::class, $batch);
        self::assertSame($batch, await $job->batch());
        self::assertSame('test-batch-id', (await $job->batch() as nonnull)->id);
        self::assertSame(
            'test-batch-name',
            (await $job->batch() as nonnull)->name,
        );
        self::assertSame(3, (await $job->batch() as nonnull)->totalJobs);
    }

    public async function testBatchingReflectsCancelledState(
    ): Awaitable<void> {
        $job = self::job();

        $job->withFakeBatch('test-batch-id', 'test-batch-name');

        // Initially not cancelled
        self::assertTrue(await $job->batching());

        // Cancel the batch and ensure batching() returns false
        await (await $job->batch() as nonnull)->cancel();
        self::assertFalse(await $job->batching());
    }

    public async function testBatchingReturnsFalseWhenBatchIsFinished(
    ): Awaitable<void> {
        $job = self::job();

        $job->withFakeBatch(
            'test-batch-id',
            'test-batch-name',
            0,
            0,
            0,
            vec[],
            dict[],
            null,
            null,
            new \DateTimeImmutable(),
        );

        self::assertFalse(await $job->batching());
    }

    private static function job(): QueuedCommand {
        return new QueuedCommand(shape('name' => 'job', 'payload' => ''));
    }
}

<<__EntryPoint>>
async function laravel_bus_batchable_test(): Awaitable<void> {
    await (new BusBatchableTest())->run();
}
