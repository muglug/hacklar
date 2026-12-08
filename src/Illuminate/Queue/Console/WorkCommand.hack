namespace Illuminate\Queue\Console;

use namespace HH\Lib\{Regex, Str};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Queue\WorkerOptions;
use type Hacklar\{CommandUsageError, OptionType};

// Runs a worker over a connection's queues, in order of priority, and
// returns its exit status.
type WorkerRunner = (function(
    string,
    vec<string>,
    WorkerOptions,
): Awaitable<int>);

/**
 * Laravel's queue:work. It reads the worker options and the connection
 * and queues, and hands them to the runner, which runs the application's
 * Worker (runNextJob with --once, daemon otherwise) as Laravel's command
 * calls its worker. Hack differences: the connection may also be given
 * with --connection, as on the other queue commands; --concurrency runs
 * that many jobs at once in the one process; --sleep defaults to half a
 * second; --timeout and --tries default to each job's own policy rather
 * than 60 seconds and one try; --backoff takes a comma-separated list.
 * Not ported: --name, --daemon and --delay (deprecated upstream), --json,
 * and the per-job console output, which the worker events carry instead.
 * A worker that stops over its memory limit ends in a CommandFailed with
 * the worker's exit status.
 */
final class WorkCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected \Illuminate\Queue\QueueManager $manager,
        protected WorkerRunner $runner,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:work [CONNECTION] [--queue=NAME,...] [--connection=DRIVER] [--once] [--stop-when-empty] [--stop-when-empty-for=SECONDS] [--max-jobs=N] [--concurrency=N] [--max-time=SECONDS] [--sleep=SECONDS] [--rest=SECONDS] [--memory=LIMIT] [--timeout=SECONDS] [--tries=N] [--backoff=SECONDS,...] [--force] [--name=NAME]',
            0,
            1,
            dict[
                'queue' => OptionType::VALUE,
                'connection' => OptionType::VALUE,
                'once' => OptionType::FLAG,
                'stop-when-empty' => OptionType::FLAG,
                'stop-when-empty-for' => OptionType::VALUE,
                'max-jobs' => OptionType::VALUE,
                'concurrency' => OptionType::VALUE,
                'max-time' => OptionType::VALUE,
                'sleep' => OptionType::VALUE,
                'rest' => OptionType::VALUE,
                'memory' => OptionType::VALUE,
                'timeout' => OptionType::VALUE,
                'tries' => OptionType::VALUE,
                'backoff' => OptionType::VALUE,
                'force' => OptionType::FLAG,
                // Laravel's worker name, which queue:listen passes on; the
                // worker here has no name, so it is accepted and unused.
                'name' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $options = $this->gatherWorkerOptions($input);
        $argument = $this->argument(0);
        $option = $this->option('connection');
        if ($argument is nonnull && $option is nonnull && $argument !== $option)
            throw new CommandUsageError(
                'Give the connection as an argument or with --connection',
            );
        list($connection, $default) =
            $this->manager->select($argument ?? $option);
        $status = await (
            $this->runner
        )($connection, $this->getQueues($default), $options);
        if ($status !== \Illuminate\Queue\Worker::EXIT_SUCCESS)
            throw new \Hacklar\CommandFailed(
                'Queue worker exceeded its memory limit',
                $status,
            );
    }

    // Get the queues to work: --queue's names, without duplicates, or the
    // connection's default queue.
    protected function getQueues(string $default): vec<string> {
        $sequence = $this->option('queue');
        return $sequence is null
            ? vec[$default]
            : vec(keyset(Str\split($sequence, ',')));
    }

    // Gather all of the queue worker options as a single object.
    protected function gatherWorkerOptions(CommandInput $input): WorkerOptions {
        $sleep = $input->integerBetween('sleep', -1, 0, 86400);
        $timeout = $input->integerBetween('timeout', -1, 0, 2147483647);
        $tries = $input->integerBetween('tries', -1, 0, 2147483647);
        $memory = $input->option('memory');
        if (
            $memory is nonnull &&
            !Regex\matches($memory, re'/^(?:[0-9]+|[0-9]+(?:\.[0-9]+)?%)$/D')
        )
            throw new CommandUsageError('Invalid --memory value');
        return new WorkerOptions(
            $sleep < 0 ? 0.5 : $sleep,
            $input->flag('stop-when-empty'),
            $input->integerBetween('max-jobs', 0, 1, \PHP_INT_MAX),
            $input->integerBetween('max-time', 0, 1, 2147483647),
            $input->integerBetween('concurrency', 1, 1, 256),
            $input->flag('once'),
            $input->integerBetween('stop-when-empty-for', 0, 0, 2147483647),
            $memory ?? 128,
            $input->integerBetween('rest', 0, 0, 86400),
            $input->flag('force'),
            $timeout < 0 ? null : $timeout,
            $tries < 0 ? null : $tries,
            self::backoff($input->option('backoff')),
        );
    }

    private static function backoff(?string $delays): vec<int> {
        if ($delays is null) return vec[];
        $backoff = vec[];
        foreach (Str\split($delays, ',') as $delay) {
            $seconds = (int)$delay;
            if (
                (string)$seconds !== $delay ||
                $seconds < 0 ||
                $seconds > 2147483647
            )
                throw new CommandUsageError('Invalid --backoff value');
            $backoff[] = $seconds;
        }
        return $backoff;
    }
}
