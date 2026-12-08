namespace Illuminate\Queue\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\OptionType;

/**
 * Laravel's queue:prune-failed. Failed jobs are kept with each queue, so
 * --connection and --queue select the store, which is always prunable.
 */
final class PruneFailedJobsCommand extends \Illuminate\Console\Command {
    public function __construct(protected FailedJobsResolver $failed) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:prune-failed [--hours=N] [--queue=NAME] [--connection=NAME]',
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
        $hours = $input->integerBetween('hours', 24, 0, 2147483647);
        $before =
            (new \DateTimeImmutable())->setTimestamp(\time() - $hours * 3600);
        $count = await (
            $this->failed
        )($this->option('connection'), $this->option('queue'))->prune($before);
        await $this->components->info((string)$count.' entries deleted.');
    }
}
