namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\IO;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\{BatchRepository, PendingBatch};
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Container\Container;
use type Illuminate\Queue\Console\RetryBatchCommand;
use type Illuminate\Support\Testing\Fakes\BatchRepositoryFake;

/**
 * Port of laravel/framework tests/Queue/RetryBatchCommandTest.php.
 *
 * The repository double is a BatchRepositoryFake, which finds no batch for
 * an unknown ID and stores batches without failed jobs. The command is
 * given the repository and a retry callback (which these tests never
 * reach), and runs through the console application, whose exit code is 1
 * when the command fails; errors are read from the error stream, where
 * Laravel buffers all output.
 *
 * Left out: testItCanBeRunInIsolation, since the Isolatable command mutex
 * is not ported.
 */
final class RetryBatchCommandTest extends TestCase {
    public async function testItFailsWhenTheBatchCannotBeFound(
    ): Awaitable<void> {
        $repository = new BatchRepositoryFake();

        list($exitCode, $output) =
            await self::runCommand($repository, 'missing-batch-id');

        self::assertSame(RetryBatchCommand::FAILURE, $exitCode);
        self::assertStringContainsString(
            'Unable to find a batch with ID [missing-batch-id].',
            $output,
        );
    }

    public async function testItFailsWhenTheBatchHasNoFailedJobs(
    ): Awaitable<void> {
        $repository = new BatchRepositoryFake();
        $batch =
            await $repository->store(new PendingBatch(new Container(), vec[]));

        list($exitCode, $output) =
            await self::runCommand($repository, $batch->id);

        self::assertSame(RetryBatchCommand::FAILURE, $exitCode);
        self::assertStringContainsString(
            'The batch with ID ['.
            $batch->id.
            '] does not contain any failed jobs.',
            $output,
        );
        self::assertStringNotContainsString(
            'Pushing failed queue jobs of the batch',
            $output,
        );
    }

    private static async function runCommand(
        BatchRepository $repository,
        string $id,
    ): Awaitable<(int, string)> {
        $artisan = new Artisan();
        (
            new RetryBatchCommand(
                $repository,
                async ($_id, $_batch) ==> {
                    throw new \RuntimeException('No job should be retried');
                },
            )
        )->register($artisan);
        $output = new IO\MemoryHandle();
        $errors = new IO\MemoryHandle();
        $exitCode = await $artisan->run(
            vec['queue:retry-batch', $id],
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                $output,
                $errors,
                false,
            ),
        );
        return tuple($exitCode, $output->getBuffer().$errors->getBuffer());
    }
}

<<__EntryPoint>>
async function laravel_retry_batch_command_test(): Awaitable<void> {
    await (new RetryBatchCommandTest())->run();
}
