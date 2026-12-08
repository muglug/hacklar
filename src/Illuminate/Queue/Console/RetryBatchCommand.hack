namespace Illuminate\Queue\Console;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Bus\BatchRepository;
use type Illuminate\Console\Application as Artisan;

/**
 * Laravel's queue:retry-batch command. Laravel calls queue:retry for each
 * failed job; here the constructor takes the callback that retries one
 * failed job ID of the given batch (whose options name its connection and
 * queue, which Hack's failed-job stores are scoped by) and reports whether
 * it was found. The Isolatable mutex is
 * not ported. A run with a missing batch or one without failed jobs ends
 * in a CommandFailed, which is the console's failure exit code.
 */
final class RetryBatchCommand extends \Illuminate\Console\Command {
    const int SUCCESS = 0;
    const int FAILURE = 1;

    public function __construct(
        protected BatchRepository $repository,
        protected (function(
            string,
            \Illuminate\Bus\Batch,
        ): Awaitable<bool>) $retry,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->interactive(
            'queue:retry-batch [ID...]',
            0,
            \PHP_INT_MAX,
            async ($args, $io) ==> {
                $this->setOutput($io);
                if ((await $this->handle($args)) !== self::SUCCESS)
                    throw new \Hacklar\CommandFailed(
                        'Some batches could not be retried.',
                        self::FAILURE,
                    );
            },
        );
    }

    // Execute the console command.
    public async function handle(vec<string> $ids): Awaitable<int> {
        $ids = self::getBatchJobIds($ids);
        $batchesFound = C\count($ids) > 0;

        if ($batchesFound) {
            await $this->info('Pushing failed batch jobs back onto the queue.');
        }

        $exitCode = self::SUCCESS;

        foreach ($ids as $batchId) {
            $batch = await $this->repository->find($batchId);

            if ($batch is null) {
                await $this->error(
                    'Unable to find a batch with ID ['.$batchId.'].',
                );

                $exitCode = self::FAILURE;

                continue;
            }

            if (C\is_empty($batch->failedJobIds)) {
                await $this->error(
                    'The batch with ID ['.
                    $batchId.
                    '] does not contain any failed jobs.',
                );

                $exitCode = self::FAILURE;

                continue;
            }

            await $this->info(
                'Pushing failed queue jobs of the batch ['.
                $batchId.
                '] back onto the queue.',
            );

            $retry = $this->retry;
            foreach ($batch->failedJobIds as $failedJobId) {
                $done = await $retry($failedJobId, $batch);
                await $this->line(
                    '  '.$failedJobId.' '.($done ? 'DONE' : 'FAIL'),
                );
            }

            await $this->newLine();
        }

        return $exitCode;
    }

    // Get the batch IDs to be retried.
    protected static function getBatchJobIds(vec<string> $ids): vec<string> {
        return Vec\filter(Vec\unique($ids), $id ==> $id !== '' && $id !== '0');
    }
}
