namespace Illuminate\Queue\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\OptionType;

/**
 * Laravel's queue:flush. Failed jobs are kept with each queue, so
 * --connection and --queue select the store to flush. A prohibited
 * command (Prohibitable) warns and exits with status 1.
 */
final class FlushFailedCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\Prohibitable;

    public function __construct(protected FailedJobsResolver $failed) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:flush [--hours=N] [--queue=NAME] [--connection=NAME]',
            0,
            0,
            dict[
                'hours' => OptionType::VALUE,
                'queue' => OptionType::VALUE,
                'connection' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        if (await $this->isProhibited())
            throw new \Hacklar\CommandFailed('', 1);
        $hours = $input->option('hours') is null
            ? null
            : $input->integerBetween('hours', 0, 0, 2147483647);
        $queue = $this->option('queue');
        await ($this->failed)($this->option('connection'), $queue)
            ->flush($hours);
        if ($hours is nonnull && $queue is nonnull) {
            await $this->components->info(
                'All jobs on the ['.
                $queue.
                '] queue that failed more than '.
                (string)$hours.
                ' hours ago have been deleted successfully.',
            );
        } else if ($hours is nonnull) {
            await $this->components->info(
                'All jobs that failed more than '.
                (string)$hours.
                ' hours ago have been deleted successfully.',
            );
        } else if ($queue is nonnull) {
            await $this->components->info(
                'All failed jobs on the ['.
                $queue.
                '] queue have been deleted successfully.',
            );
        } else {
            await $this->components
                ->info('All failed jobs deleted successfully.');
        }
    }
}
