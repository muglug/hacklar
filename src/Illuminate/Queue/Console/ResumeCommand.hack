namespace Illuminate\Queue\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\OptionType;

/**
 * Laravel's queue:resume: resumes a CONNECTION:QUEUE, or every queue with --all.
 * A missing queue name ends in a CommandFailed, the console's failure exit.
 */
final class ResumeCommand extends \Illuminate\Console\Command {
    use Concerns\ParsesQueue;

    public function __construct(
        protected \Illuminate\Queue\QueueManager $manager,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:resume [QUEUE] [--all]',
            0,
            1,
            dict['all' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        if ($input->flag('all')) {
            await $this->manager->resumeAll();
            await $this->components->info(
                'Job processing on all queues across all connections has been resumed.',
            );
            return;
        }
        $queue = $this->argument(0);
        if ($queue is null)
            throw new \Hacklar\CommandFailed(
                'A queue name is required unless the --all option is used.',
                1,
            );
        list($connection, $name) = $this->parseQueue($queue, $this->manager);
        await $this->manager->resume($connection, $name);
        await $this->components->info(
            'Job processing on queue ['.
            $connection.
            ':'.
            $name.
            '] has been resumed.',
        );
    }
}
