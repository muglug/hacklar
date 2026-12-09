namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Queue\Jobs\DatabaseJob;
use type Illuminate\Queue\Middleware\SkipIfBatchCancelled;

/**
 * Port of laravel/framework
 * tests/Integration/Queue/SkipIfBatchCancelledTest.php.
 *
 * Laravel serializes a Batchable job whose middleware() lists
 * SkipIfBatchCancelled and runs it through CallQueuedHandler with a
 * mocked queue job. Here the job is a bus command with a fake batch
 * (withFakeBatch(), cancelled or not), carried by a queue job, and the
 * middleware runs around a handler that records that it ran
 * (QueueMiddlewareFixture).
 */
final class SkipIfBatchCancelledTest extends TestCase {
    public async function testJobsAreSkippedOnceBatchIsCancelled(
    ): Awaitable<void> {
        list($beforeCancelled, $_) = self::command()->withFakeBatch();
        list($afterCancelled, $_) = self::command()
            ->withFakeBatch(
                '',
                '',
                0,
                0,
                0,
                vec[],
                dict[],
                null,
                new \DateTimeImmutable(),
            );

        self::assertTrue(await self::handled($beforeCancelled));
        self::assertFalse(await self::handled($afterCancelled));
    }

    private static async function handled(
        QueuedCommand $command,
    ): Awaitable<bool> {
        $job = new DatabaseJob(
            'simple-test-uuid',
            QueuedCommand::JOB,
            'default',
            1,
            'database',
            null,
            $command,
            null,
            '',
        );
        return await QueueMiddlewareFixture::call(
            $job,
            vec[new SkipIfBatchCancelled()],
        );
    }

    private static function command(): QueuedCommand {
        return new QueuedCommand(
            shape('name' => 'SkipCancelledBatchableTestJob', 'payload' => ''),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_skip_if_batch_cancelled_test(
): Awaitable<void> {
    await (new SkipIfBatchCancelledTest())->run();
}
