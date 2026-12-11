namespace Illuminate\Queue\Console;

use namespace HH\Lib\{Dict, Math, Regex, Str};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{WorkerEvent, WorkerOptions, WorkerStopReason};
use type Illuminate\Queue\Events\{
    JobFailed,
    JobProcessed,
    JobProcessing,
    JobReleasedAfterException,
    WorkerQueuePaused,
    WorkerQueueResumed,
    WorkerStopping,
};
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
 * Not ported: --name (the runner builds the worker) and --daemon and
 * --delay (deprecated upstream). A worker that stops over its memory
 * limit ends in a CommandFailed with the worker's exit status.
 *
 * The per-job console output (plain or --json) is written from the
 * worker events the command is given, where Laravel listens on the
 * application's dispatcher. Those events carry a delivery (ID, name,
 * queue and attempts) rather than a Job, so a processed job is written
 * DONE even when it released itself, and logFailedJob has nothing to
 * log: the queue records its own failures. A stop reason is described
 * by stopReasonDescription, since Hack enums have no methods. The
 * maintenance check is the callback the command is given.
 */
final class WorkCommand extends \Illuminate\Console\Command {
    use \Illuminate\Support\InteractsWithTime;

    // Indicates whether the event listeners have been registered.
    private static bool $hasRegisteredListeners = false;

    // Holds the start time of the last processed job, if any.
    protected ?float $latestStartedAt = null;

    public function __construct(
        protected \Illuminate\Queue\QueueManager $manager,
        protected WorkerRunner $runner,
        protected ?Dispatcher<WorkerEvent> $events = null,
        protected ?(function(): bool) $isDownForMaintenance = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:work [CONNECTION] [--queue=NAME,...] [--connection=DRIVER] [--once] [--stop-when-empty] [--stop-when-empty-for=SECONDS] [--max-jobs=N] [--concurrency=N] [--max-time=SECONDS] [--sleep=SECONDS] [--rest=SECONDS] [--memory=LIMIT] [--timeout=SECONDS] [--tries=N] [--backoff=SECONDS,...] [--force] [--name=NAME] [--json]',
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
                'json' => OptionType::FLAG,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $options = $this->gatherWorkerOptions($input);
        if ($this->downForMaintenance() && $options->once) {
            await \HH\Asio\usleep((int)($options->sleep * 1000000));
            return;
        }
        $this->listenForEvents();
        $argument = $this->argument(0);
        $option = $this->option('connection');
        if ($argument is nonnull && $option is nonnull && $argument !== $option)
            throw new CommandUsageError(
                'Give the connection as an argument or with --connection',
            );
        list($connection, $default) =
            $this->manager->select($argument ?? $option);
        $status = await $this->runWorker(
            $connection,
            $this->getQueue($default),
            $options,
        );
        if ($status !== \Illuminate\Queue\Worker::EXIT_SUCCESS)
            throw new \Hacklar\CommandFailed(
                'Queue worker exceeded its memory limit',
                $status,
            );
    }

    // Run the worker instance over the comma-separated queues.
    protected function runWorker(
        string $connection,
        string $queue,
        WorkerOptions $options,
    ): Awaitable<int> {
        return ($this->runner)($connection, Str\split($queue, ','), $options);
    }

    // Get the queue name for the worker: --queue's names, or the
    // connection's default queue.
    protected function getQueue(string $connection): string {
        return Str\join($this->getQueues($connection), ',');
    }

    // Determine if the worker should run in maintenance mode.
    protected function downForMaintenance(): bool {
        if ($this->option('force') is nonnull) return false;
        $check = $this->isDownForMaintenance;
        return $check is nonnull && $check();
    }

    // Listen for the queue events in order to update the console output.
    protected function listenForEvents(): void {
        $events = $this->events;
        if (self::$hasRegisteredListeners || $events is null) return;
        $events->listen(async $event ==> {
            if ($event is JobProcessing)
                await $this->writeOutput($event->job, 'starting');
            else if ($event is JobProcessed)
                await $this->writeOutput($event->job, 'success');
            else if ($event is JobReleasedAfterException)
                await $this->writeOutput(
                    $event->job,
                    'released_after_exception',
                );
            else if ($event is JobFailed) {
                await $this->writeOutput(
                    $event->job,
                    'failed',
                    $event->exception,
                );
                $this->logFailedJob($event);
            } else if ($event is WorkerQueuePaused)
                await $this->writeQueueStatus(
                    $event->connectionName,
                    $event->queue,
                    'paused',
                );
            else if ($event is WorkerQueueResumed)
                await $this->writeQueueStatus(
                    $event->connectionName,
                    $event->queue,
                    'resumed',
                );
            else if ($event is WorkerStopping)
                await $this->writeStopReason($event);
        });
        self::$hasRegisteredListeners = true;
    }

    // Write the status output for the queue worker.
    protected async function writeOutput(
        \Hacklar\JobDelivery $job,
        string $status,
        ?\Throwable $exception = null,
    ): Awaitable<void> {
        if ($this->getOutput()->isQuiet()) return;
        if ($this->outputUsingJson())
            await $this->writeOutputAsJson($job, $status, $exception);
        else await $this->writeOutputForCli($job, $status);
    }

    // Write the paused or resumed status of a queue.
    protected async function writeQueueStatus(
        string $connection,
        string $queue,
        string $status,
    ): Awaitable<void> {
        $output = $this->getOutput();
        if ($output->isQuiet()) return;
        if ($this->outputUsingJson()) {
            await $output->writeln(
                \json_encode(dict[
                    'level' => 'warning',
                    'connection' => $connection,
                    'queue' => $queue,
                    'status' => $status,
                    'timestamp' => $this->formatNow('Y-m-d\\TH:i:s.uP'),
                ]) as string,
            );
            return;
        }
        await $output->writeln(Str\format(
            '  %s Queue %s %s',
            $this->formatNow('Y-m-d H:i:s'),
            $queue,
            $status === 'paused' ? 'PAUSED' : 'RESUMED',
        ));
    }

    // Write the reason the worker stopped.
    protected async function writeStopReason(
        WorkerStopping $event,
    ): Awaitable<void> {
        $output = $this->getOutput();
        $reason = $event->reason;
        if ($output->isQuiet() || $reason is null) return;
        if ($this->outputUsingJson()) {
            $memory = $event->memoryUsage;
            await $output->writeln(
                \json_encode(dict[
                    'level' => $event->status === 0 ? 'info' : 'warning',
                    'connection' => $event->connectionName,
                    'queue' => $event->queue,
                    'status' => 'stopped',
                    'reason' => $reason,
                    'exit_code' => $event->status,
                    'jobs_processed' => $event->jobsProcessed,
                    'memory' =>
                        $memory is null ? null : Math\round((float)$memory, 1),
                    'timestamp' => $this->formatNow('Y-m-d\\TH:i:s.uP'),
                ]) as string,
            );
            return;
        }
        await $output->writeln(Str\format(
            '  %s Worker STOPPED %s',
            $this->formatNow('Y-m-d H:i:s'),
            self::stopReasonDescription($reason),
        ));
    }

    // Laravel's WorkerStopReason::description.
    private static function stopReasonDescription(
        WorkerStopReason $reason,
    ): string {
        switch ($reason) {
            case WorkerStopReason::Interrupted:
                return 'Interrupted';
            case WorkerStopReason::LostConnection:
                return 'Lost connection';
            case WorkerStopReason::MaxJobsExceeded:
                return 'Maximum jobs exceeded';
            case WorkerStopReason::MaxMemoryExceeded:
                return 'Memory limit exceeded';
            case WorkerStopReason::MaxTimeExceeded:
                return 'Maximum run time exceeded';
            case WorkerStopReason::QueueEmpty:
                return 'Queue empty';
            case WorkerStopReason::QueueEmptyFor:
                return 'Queue empty for the configured duration';
            case WorkerStopReason::ReceivedRestartSignal:
                return 'Received restart signal';
            case WorkerStopReason::TimedOut:
                return 'Job timed out';
        }
    }

    // Format the status output for the queue worker.
    protected async function writeOutputForCli(
        \Hacklar\JobDelivery $job,
        string $status,
    ): Awaitable<void> {
        $output = $this->getOutput();
        $verbose = $output->isVerbose();
        $details =
            $verbose ? Str\format(' %s %s', $job['id'], $job['queue']) : '';
        $line = '  '.$this->formatNow('Y-m-d H:i:s').' '.$job['name'].$details;
        $width = self::terminalWidth();
        if ($status === 'starting') {
            $this->latestStartedAt = self::microtime();
            $dots = Math\maxva($width - Str\length($line) - 9, 0);
            await $output->writeln($line.' '.Str\repeat('.', $dots).' RUNNING');
            return;
        }
        $runTime = $this->runTimeForHumans(
            $this->latestStartedAt ?? self::microtime(),
        );
        $memory = $verbose
            ? (string)Math\round((float)\memory_get_usage(true) / 1048576.0, 1).
            'MB'
            : '';
        $result = $status === 'success' ? 'DONE' : 'FAIL';
        $timing = $runTime.($memory === '' ? '' : ' '.$memory);
        $dots = Math\maxva(
            $width -
                Str\length($line) -
                Str\length($timing) -
                Str\length($result) -
                3,
            0,
        );
        await $output->writeln(
            $line.' '.Str\repeat('.', $dots).' '.$timing.' '.$result,
        );
    }

    // Write the status output for the queue worker in JSON format.
    protected async function writeOutputAsJson(
        \Hacklar\JobDelivery $job,
        string $status,
        ?\Throwable $exception = null,
    ): Awaitable<void> {
        $log = Dict\filter(
            dict[
                'level' => $status === 'starting' || $status === 'success'
                    ? 'info'
                    : 'warning',
                'id' => $job['id'],
                'uuid' => $job['id'],
                'connection' =>
                    $this->option('connection') ?? $this->argument(0),
                'queue' => $job['queue'],
                'job' => $job['name'],
                'status' => $status,
                'attempts' => $job['attempts'],
                'exception' => $exception is null ? '' : \get_class($exception),
                'message' => $exception?->getMessage(),
                'timestamp' => $this->formatNow('Y-m-d\\TH:i:s.uP'),
            ],
            $value ==> $value !== null && $value !== '' && $value !== 0,
        );
        if ($status === 'starting') $this->latestStartedAt = self::microtime();
        else
            $log['duration'] = Math\round(
                self::microtime() -
                    ($this->latestStartedAt ?? self::microtime()),
                6,
            );
        await $this->getOutput()->writeln(\json_encode($log) as string);
    }

    // Store a failed job event: the queue records its own failures, so
    // there is nothing to log.
    protected function logFailedJob(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ JobFailed $event): void {}

    // Get the current date / time.
    protected function now(): \DateTimeImmutable {
        return new \DateTimeImmutable('now');
    }

    private function formatNow(string $format): string {
        return (string)$this->now()->format($format);
    }

    private static function microtime(): float {
        return (float)\microtime(true);
    }

    // Determine if the worker should output using JSON.
    protected function outputUsingJson(): bool {
        return $this->option('json') is nonnull;
    }

    // Reset static variables.
    public static function flushState(): void {
        self::$hasRegisteredListeners = false;
    }

    private static function terminalWidth(): int {
        $columns = \getenv('COLUMNS');
        $width = $columns is string ? (int)$columns : 0;
        return $width > 0 ? $width : 80;
    }

    // Get the queues to work: --queue's names, without duplicates, or the
    // connection's default queue.
    private function getQueues(string $default): vec<string> {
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
            'default',
            self::backoff($input->option('backoff')),
            $memory ?? 128,
            $timeout < 0 ? null : $timeout,
            $sleep < 0 ? 0.5 : $sleep,
            $tries < 0 ? null : $tries,
            $input->flag('force'),
            $input->flag('stop-when-empty'),
            $input->integerBetween('max-jobs', 0, 1, \PHP_INT_MAX),
            $input->integerBetween('max-time', 0, 1, 2147483647),
            $input->integerBetween('rest', 0, 0, 86400),
            $input->integerBetween('stop-when-empty-for', 0, 0, 2147483647),
            $input->integerBetween('concurrency', 1, 1, 256),
            $input->flag('once'),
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
