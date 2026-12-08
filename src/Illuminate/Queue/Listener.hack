namespace Illuminate\Queue;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Process\{Factory, PendingProcess};
use type Illuminate\Support\ProcessUtils;

/**
 * Laravel's queue listener: runs queue:work --once in a child process
 * over and over. The child is an Illuminate\Process PendingProcess rather
 * than a Symfony Process. Its command is the shell command line
 * Illuminate\Console\Application::formatCommandString builds, as the HHVM
 * binary may carry repo flags. There is no global --env option, so the
 * environment reaches the child as APP_ENV. The worker's output goes to
 * the output handler as it arrives.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel API: stop() and memoryExceeded() may be overridden. */
class Listener {
    // The output handler callback.
    protected ?(function(string, string): void) $outputHandler = null;

    // Create a new queue listener.
    public function __construct(
        protected string $commandPath,
        ?Factory $processes = null,
    ) {
        $this->processes = $processes ?? new Factory();
    }

    // The process factory the workers run through.
    protected Factory $processes;

    // Get the PHP binary; here the escaped HHVM command.
    protected function phpBinary(): string {
        return \Illuminate\Console\Application::phpBinary();
    }

    // Get the Artisan binary, escaped.
    protected function artisanBinary(): string {
        return \Illuminate\Console\Application::artisanBinary();
    }

    // Listen to the given queue connection.
    public async function listen(
        ?string $connection,
        string $queue,
        ListenerOptions $options,
    ): Awaitable<noreturn> {
        $process = $this->makeProcess($connection, $queue, $options);

        while (true) {
            await $this->runProcess($process, $options->memory);

            if ($options->rest > 0)
                await \HH\Asio\usleep((int)($options->rest * 1000000));
        }
    }

    // Create a new process for the worker.
    public function makeProcess(
        ?string $connection,
        string $queue,
        ListenerOptions $options,
    ): PendingProcess {
        $command = $this->createCommand($connection, $queue, $options);

        $process = $this->processes
            ->newPendingProcess()
            ->command($command)
            ->path($this->commandPath);
        $timeout = $options->timeout;
        if ($timeout is null || $timeout === 0) $process->forever();
        else $process->timeout($timeout);

        // If the environment is set, the workers run under it. Otherwise,
        // they run under the default environment, which is not always
        // right.
        if ($options->environment is nonnull)
            $process->env($this->addEnvironment(dict[], $options));

        return $process;
    }

    // Add the environment option to the given environment variables.
    protected function addEnvironment(
        dict<string, ?string> $environment,
        ListenerOptions $options,
    ): dict<string, ?string> {
        $environment['APP_ENV'] = $options->environment;
        return $environment;
    }

    // Create the command line for the queue worker.
    protected function createCommand(
        ?string $connection,
        string $queue,
        ListenerOptions $options,
    ): string {
        $arguments = Vec\filter_nulls(vec[
            'queue:work',
            $connection,
            '--once',
            '--name='.$options->name,
            '--queue='.$queue,
            '--backoff='.
            Str\join(
                Vec\map($options->backoff, $delay ==> (string)$delay),
                ',',
            ),
            '--memory='.(string)$options->memory,
            '--sleep='.(string)$options->sleep,
            '--tries='.(string)($options->maxTries ?? 0),
            $options->force ? '--force' : null,
        ]);

        return Str\format(
            '%s %s %s',
            $this->phpBinary(),
            $this->artisanBinary(),
            Str\join(
                Vec\map(
                    $arguments,
                    $argument ==> ProcessUtils::escapeArgument($argument),
                ),
                ' ',
            ),
        );
    }

    // Run the given process.
    public async function runProcess(
        PendingProcess $process,
        WorkerMemoryLimit $memory,
    ): Awaitable<void> {
        await $process->run(
            null,
            ($type, $line) ==> $this->handleWorkerOutput($type, $line),
        );

        // Once the job has run, check whether the memory limit has been
        // exceeded. If it has, stop so the process manager restarts the
        // listener with a clean slate of memory.
        if ($this->memoryExceeded($memory)) $this->stop();
    }

    // Handle output from the worker process.
    protected function handleWorkerOutput(string $type, string $line): void {
        $handler = $this->outputHandler;
        if ($handler is nonnull) $handler($type, $line);
    }

    // Determine if the memory limit (megabytes) has been exceeded. A
    // percentage limit is left to the worker, which reads PHP's limit.
    public function memoryExceeded(WorkerMemoryLimit $memoryLimit): bool {
        if ($memoryLimit is string && Str\ends_with($memoryLimit, '%'))
            return false;
        return
            ((float)\memory_get_usage(true) / 1048576.0) >= (int)$memoryLimit;
    }

    // Stop listening and bail out of the script.
    public function stop(): void {
        exit(0);
    }

    // Set the output handler callback.
    public function setOutputHandler(
        (function(string, string): void) $outputHandler,
    ): void {
        $this->outputHandler = $outputHandler;
    }
}
