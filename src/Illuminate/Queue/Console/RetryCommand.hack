namespace Illuminate\Queue\Console;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\OptionType;

/**
 * Laravel's queue:retry. Failed jobs are kept with each queue, so
 * --connection and --queue select the store, and the queue's own retry
 * puts the stored delivery back with its attempts reset (dispatching
 * JobRetryRequested) where Laravel pushes the raw payload again. "all", or
 * --queue without IDs, retries every failed job of the store. Not ported:
 * --range, since job IDs are not numeric.
 */
final class RetryCommand extends \Illuminate\Console\Command {
    public function __construct(protected FailedJobsResolver $failed) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:retry [ID...] [--queue=NAME] [--connection=NAME]',
            0,
            \PHP_INT_MAX,
            dict[
                'queue' => OptionType::VALUE,
                'connection' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $failer = (
            $this->failed
        )($this->option('connection'), $this->option('queue'));
        $ids = await $this->getJobIds($failer);
        $jobsFound = C\count($ids) > 0;
        if ($jobsFound)
            await $this->components
                ->info('Pushing failed queue jobs back onto the queue.');
        foreach ($ids as $id) {
            if (await $failer->find($id) is null) {
                await $this->components
                    ->error('Unable to find failed job with ID ['.$id.'].');
                continue;
            }
            await $this->components->task($id, () ==> $failer->retry($id));
        }
        if ($jobsFound) await $this->newLine();
        else await $this->components->info('No retryable jobs found.');
    }

    // Get the job IDs to be retried.
    protected async function getJobIds(
        \Hacklar\QueueFailedJobProvider $failer,
    ): Awaitable<vec<string>> {
        $ids = $this->arguments();
        $queue = $this->option('queue');
        if ($ids === vec['all'] || ($ids === vec[] && $queue is nonnull)) {
            $ids = await $failer->ids();
            if ($ids === vec[] && $queue is nonnull)
                await $this->components->error(
                    'Unable to find failed jobs for queue ['.$queue.'].',
                );
            return $ids;
        }
        return Vec\filter(Vec\unique($ids), $id ==> $id !== '');
    }
}
