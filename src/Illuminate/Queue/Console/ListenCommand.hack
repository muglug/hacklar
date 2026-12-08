namespace Illuminate\Queue\Console;

use namespace HH\Lib\Str;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Illuminate\Queue\{Listener, ListenerOptions, QueueManager};
use type Hacklar\{CommandUsageError, OptionType};

/**
 * Laravel's queue:listen: runs queue:work --once in a fresh child process
 * for each job (see Listener). The connection's default queue comes from
 * the QueueManager where Laravel reads queue.connections.*.queue, and
 * --env reaches the child as APP_ENV. --delay is Laravel's deprecated
 * name for --backoff.
 */
final class ListenCommand extends \Illuminate\Console\Command {
    // Create a new queue listen command.
    public function __construct(
        protected Listener $listener,
        protected QueueManager $manager,
    ) {
        $this->setOutputHandler($listener);
    }

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:listen [CONNECTION] [--name=NAME] [--delay=SECONDS] [--backoff=SECONDS] [--force] [--memory=MB] [--queue=NAME] [--sleep=SECONDS] [--rest=SECONDS] [--timeout=SECONDS] [--tries=N] [--env=ENV]',
            0,
            1,
            dict[
                'name' => OptionType::VALUE,
                'delay' => OptionType::VALUE,
                'backoff' => OptionType::VALUE,
                'force' => OptionType::FLAG,
                'memory' => OptionType::VALUE,
                'queue' => OptionType::VALUE,
                'sleep' => OptionType::VALUE,
                'rest' => OptionType::VALUE,
                'timeout' => OptionType::VALUE,
                'tries' => OptionType::VALUE,
                'env' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        // The queue for the connection comes from the queue configuration
        // of the connection the command runs.
        $connection = $this->argument(0);
        $queue = $this->getQueue($connection);

        await $this->components->info(Str\format(
            'Processing jobs from the [%s] %s.',
            $queue,
            Str\contains($queue, ',') ? 'queues' : 'queue',
        ));

        await $this->listener
            ->listen($connection, $queue, $this->gatherOptions($input));
    }

    // Get the name of the queue connection to listen on.
    protected function getQueue(?string $connection): string {
        return $this->option('queue') ?? $this->manager->select($connection)[1];
    }

    // Get the listener options for the command.
    protected function gatherOptions(CommandInput $input): ListenerOptions {
        $backoff = $this->option('backoff') ?? $this->option('delay') ?? '0';
        $seconds = (int)$backoff;
        if ((string)$seconds !== $backoff || $seconds < 0)
            throw new CommandUsageError('Invalid --backoff value');

        return new ListenerOptions(
            $this->option('name') ?? 'default',
            $this->option('env'),
            vec[$seconds],
            $input->integerBetween('memory', 128, 0, 2147483647),
            $input->integerBetween('timeout', 60, 0, 2147483647),
            $input->integerBetween('sleep', 3, 0, 86400),
            $input->integerBetween('tries', 1, 0, 2147483647),
            $input->flag('force'),
            $input->integerBetween('rest', 0, 0, 86400),
        );
    }

    // Set the options on the queue listener: the worker's output is
    // written to the command's output.
    protected function setOutputHandler(Listener $listener): void {
        $listener->setOutputHandler(($_type, $line) ==> {
            \HH\Asio\join($this->getOutput()->write($line));
        });
    }
}
