namespace Illuminate\Queue\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\OptionType;

/**
 * Laravel's queue:restart: asks workers to exit after their current job.
 * Laravel stores the restart time in the cache under
 * illuminate:queue:restart; here the application stores a new restart
 * generation, which the Worker's restart callback reads, through the
 * $restart callback. --connection and --queue restart only the workers of
 * that connection or queue. It uses InteractsWithTime, as Laravel's does
 * for the stored time.
 */
final class RestartCommand extends \Illuminate\Console\Command {
    use \Illuminate\Support\InteractsWithTime;

    public function __construct(
        protected (function(?string, ?string): Awaitable<void>) $restart,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:restart [--queue=NAME] [--connection=NAME]',
            0,
            0,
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
        await (
            $this->restart
        )($this->option('connection'), $this->option('queue'));
        await $this->components->info('Broadcasting queue restart signal.');
    }
}
