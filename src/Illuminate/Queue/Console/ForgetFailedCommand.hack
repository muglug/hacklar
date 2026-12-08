namespace Illuminate\Queue\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\OptionType;

/**
 * Laravel's queue:forget. Failed jobs are kept with each queue, so
 * --connection and --queue select the store. A missing ID ends in a
 * CommandFailed after the others are deleted.
 */
final class ForgetFailedCommand extends \Illuminate\Console\Command {
    public function __construct(protected FailedJobsResolver $failed) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:forget ID... [--queue=NAME] [--connection=NAME]',
            1,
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
        $missing = false;
        foreach ($input->arguments as $id) {
            if (await $failer->forget($id)) {
                await $this->components
                    ->info('Failed job ['.$id.'] deleted successfully.');
            } else {
                await $this->components
                    ->error('No failed job matches the ID ['.$id.'].');
                $missing = true;
            }
        }
        if ($missing)
            throw new \Hacklar\CommandFailed(
                'Some failed jobs were not found.',
                1,
            );
    }
}
