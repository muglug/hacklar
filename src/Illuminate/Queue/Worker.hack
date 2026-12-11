namespace Illuminate\Queue;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobFailed,
    JobPopped,
    JobPopping,
    JobQueued,
    JobQueueing,
    JobProcessed,
    JobProcessing,
    JobReleased,
    JobReleasedAfterException,
    JobRetryRequested,
    JobTimedOut,
    Looping,
    WorkerIdle,
    WorkerInterrupted,
    WorkerPausing,
    WorkerQueuePaused,
    WorkerQueueResumed,
    WorkerResuming,
    WorkerStarting,
    WorkerStopping,
};
use type Hacklar\{EventDecision, WorkerOptionsContext};

type ProcessQueuedJob = (function(): Awaitable<bool>);
// A popUsing callback: (pop, queue) to the job, where pop(queue) pops a
// job from the worker's connection.
type WorkerPopCallback = (function(
    (function(string): Awaitable<?Jobs\Job>),
    string,
): Awaitable<?Jobs\Job>);
case type MaintenanceStatus = bool | Awaitable<bool>;
case type WorkerEvent = WorkerStarting
    | Looping
    | WorkerIdle
    | WorkerInterrupted
    | WorkerPausing
    | WorkerResuming
    | WorkerQueuePaused
    | WorkerQueueResumed
    | WorkerStopping
    | JobPopping
    | JobPopped
    | JobProcessing
    | JobProcessed
    | JobReleased
    | JobExceptionOccurred
    | JobReleasedAfterException
    | JobFailed
    | JobAttempted
    | JobQueueing
    | JobQueued
    | JobRetryRequested
    | JobTimedOut
    | Events\JobDebounced
    | Events\JobInterrupted;

/**
 * Laravel's queue worker. The daemon loop drives one callback per queue,
 * Hacklar\JobQueue's workOne, which claims, runs and settles the next
 * delivery, so a job's attempts, backoff and failure are JobQueue's.
 * Laravel's Job-object path is ported beside it: getNextJob pops a job
 * from a driver Queue (or a popUsing callback), and runJob and process
 * run it with Laravel's attempt, exception, backoff and failure rules and
 * events. A Hack job has no fire(): process runs it through the handler
 * fireUsing() gives. A popped job only marks delete, release and fail, so
 * its driver queue settles it afterwards (finish, postpone or reject).
 *
 * HHVM cannot deliver SIGALRM to a running job, so registerTimeoutHandler
 * starts the job's cooperative deadline (Job::begin) and resetTimeoutHandler
 * has nothing to cancel. Exceptions are reported through reportUsing's
 * callback or error_log, since the worker holds no exception handler, and
 * markJobAsFailedIfItShouldntBeRetried asks the handler shouldStopRetriesUsing()
 * gives. The restart signal is read from the cache setCache() gives under
 * illuminate:queue:restart, or from the restart callback.
 */
final class Worker {
    use \Illuminate\Database\DetectsLostConnections;

    const int EXIT_SUCCESS = 0;
    const int EXIT_ERROR = 1;
    const int EXIT_MEMORY_LIMIT = 12;

    // The name of the worker.
    protected ?string $name = null;

    // The queue manager instance.
    protected ?QueueManager $manager = null;

    // The cache repository implementation.
    protected ?\Illuminate\Contracts\Cache\Repository $cache = null;

    // The number of jobs processed since the worker started.
    protected int $jobsProcessed = 0;

    // When the last job was processed.
    protected ?float $lastJobProcessedAt = null;

    // The job currently being processed.
    public ?Jobs\Job $currentJob = null;

    // Hack-only: the running job's Interruptible command, which a
    // fireUsing callback sets for notifyJobOfSignal.
    public ?\Illuminate\Contracts\Queue\Interruptible $currentCommand = null;

    public bool $shouldQuit = false;

    // Indicates if the worker lost its connection.
    public bool $lostConnection = false;

    public bool $paused = false;

    // The queues that are currently paused.
    protected vec<string> $pausedQueues = vec[];

    // The callbacks used to pop jobs from queues, by worker name.
    private static dict<string, WorkerPopCallback> $popCallbacks = dict[];

    // The exit code to use when memory is exceeded.
    public static ?int $memoryExceededExitCode = null;

    // The exit code to use when a job times out.
    public static ?int $timedOutExitCode = null;

    // Indicates if the worker should exit when a job times out.
    public static bool $killOnTimeout = true;

    // The callback used to kill the worker.
    private static ?(function(int): void) $killCallback = null;

    // Indicates if job exceptions should be reported.
    public static bool $reportJobExceptions = true;

    // The callback used to report job exceptions.
    private static ?(function(\Throwable, ?Jobs\Job): void) $reportCallback =
        null;

    // Indicates if the worker should stop when a connection is lost.
    public static bool $stopOnLostConnection = true;

    // Indicates if the worker should check for the restart signal.
    public static bool $restartable = true;

    // Indicates if the worker should check for paused queues.
    public static bool $pausable = true;

    // Hack-only: runs a job process() was given (Laravel's Job::fire).
    private ?(function(Jobs\Job): Awaitable<void>) $fire = null;

    // Hack-only: Laravel's ExceptionHandler::shouldStopRetries.
    private ?(function(\Throwable): bool) $shouldStopRetries = null;
    // Signal handlers cannot await, so their events wait for the next loop step.
    private vec<WorkerEvent> $signalEvents = vec[];
    private ?(function(): void) $interrupt = null;

    public function __construct(
        private (function(): MaintenanceStatus) $isDownForMaintenance,
        private (function(string, ?string): Awaitable<bool>) $isPaused,
        private (function(
            string,
            ?string,
        ): Awaitable<mixed>) $restartGeneration,
        private ?Dispatcher<WorkerEvent> $events = null,
        private ?(function(
            string,
            vec<string>,
        ): Awaitable<vec<string>>) $getPausedQueues = null,
    ) {}

    public async function daemon(
        string $connectionName,
        dict<string, ProcessQueuedJob> $queues,
        WorkerOptions $options,
        (function(): bool) $running,
        (function(int): Awaitable<void>) $pause,
        ?float $startedAt = null,
        ?(function(): void) $interrupt = null,
    ): Awaitable<int> {
        $options = clone $options;
        self::validateAttemptDefaults($options);
        $sleepMillis = self::milliseconds($options->sleep);
        $restMillis = self::milliseconds($options->rest);
        invariant(
            $options->concurrency > 0,
            'Worker concurrency must be positive',
        );
        invariant(
            $options->maxJobs >= 0 &&
                $options->maxTime >= 0 &&
                $options->stopWhenEmptyFor >= 0,
            'Worker limits must be nonnegative',
        );
        $startTime = $startedAt ?? $this->currentTime();
        $deadline = $startTime + $options->maxTime;
        $names = Vec\keys($queues);
        $queue = Str\join($names, ',');
        $scopes = Vec\concat(vec[null], $names);
        $generations = () ==> Vec\map_async(
            $scopes,
            $name ==> ($this->restartGeneration)($connectionName, $name),
        );

        $started = await $generations();
        await $this->dispatch(
            new WorkerStarting($connectionName, $queue, clone $options),
        );
        $count = 0;
        $pausedQueues = keyset[];
        $lastJobProcessedAt = null;
        $reason = null;
        $status = self::EXIT_SUCCESS;
        $signals = $this->supportsAsyncSignals();
        if ($signals) {
            $this->interrupt = $interrupt;
            $this->listenForSignals($connectionName, $queue, $options);
        }
        $active = () ==> {
            if ($signals) \pcntl_signal_dispatch();
            return !$this->shouldQuit && $running();
        };

        try {
            while (true) {
                $continue = $active();
                await $this->raiseSignalEvents();
                if (!$continue) {
                    $reason = WorkerStopReason::Interrupted;
                    break;
                }
                $ran = 0;
                $shouldRun = await $this->daemonShouldRun(
                    $options,
                    $connectionName,
                    $queue,
                );
                if ($shouldRun) {
                    list($ready, $pausedQueues) = await $this->readyQueues(
                        $connectionName,
                        $queues,
                        $pausedQueues,
                    );
                    $slots = $options->once
                        ? 1
                        : (
                            $options->maxJobs > 0
                                ? Math\minva(
                                    $options->concurrency,
                                    $options->maxJobs - $count,
                                )
                                : $options->concurrency
                        );
                    list($ran, $completedAt) = await $this->runAvailableJobs(
                        $ready,
                        $slots,
                        $active,
                        $options,
                    );
                    if ($completedAt is nonnull) {
                        $lastJobProcessedAt = $completedAt;
                    } else if (!C\is_empty($ready)) {
                        await $this->dispatch(new WorkerIdle(
                            $connectionName,
                            $queue,
                            clone $options,
                        ));
                    }
                }
                $count += $ran;
                if ($options->once) break;

                $idleDeadline = $ran === 0 && $options->stopWhenEmptyFor > 0
                    ? ($lastJobProcessedAt ?? $startTime) +
                    $options->stopWhenEmptyFor
                    : null;
                // A paused worker waits at least one second, as in pauseWorker().
                $interval =
                    !$shouldRun && $sleepMillis === 0 ? 1000 : $sleepMillis;
                $now = $this->currentTime();
                $remaining = $options->maxTime === 0
                    ? $interval
                    : (int)(1000 * ($deadline - $now));
                if ($ran > 0 && $restMillis > 0) {
                    await $pause($restMillis);
                } else if (
                    $ran === 0 &&
                    !$options->stopWhenEmpty &&
                    (
                        $options->maxTime === 0 ||
                        $remaining > 0 ||
                        ($idleDeadline is nonnull && $now >= $idleDeadline)
                    )
                ) {
                    await $pause(
                        Math\minva(Math\maxva($remaining, 0), $interval),
                    );
                }

                $now = $this->currentTime();
                $continue = $active();
                await $this->raiseSignalEvents();
                if (!$continue) {
                    $reason = WorkerStopReason::Interrupted;
                    break;
                }
                if ($this->memoryExceeded($options->memory)) {
                    $status = self::EXIT_MEMORY_LIMIT;
                    $reason = WorkerStopReason::MaxMemoryExceeded;
                    break;
                }
                if ((await $generations()) !== $started) {
                    $reason = WorkerStopReason::ReceivedRestartSignal;
                    break;
                }
                if ($ran === 0 && $options->stopWhenEmpty) {
                    $reason = WorkerStopReason::QueueEmpty;
                    break;
                }
                if ($idleDeadline is nonnull && $now >= $idleDeadline) {
                    $reason = WorkerStopReason::QueueEmptyFor;
                    break;
                }
                if ($options->maxTime > 0 && $now >= $deadline) {
                    $reason = WorkerStopReason::MaxTimeExceeded;
                    break;
                }
                if ($options->maxJobs > 0 && $count >= $options->maxJobs) {
                    $reason = WorkerStopReason::MaxJobsExceeded;
                    break;
                }
            }
        } catch (TimeoutExceededException $failure) {
            // A fail-fast poll is already stopping, so report the reason before propagating.
            await $this->stop(
                self::EXIT_ERROR,
                $options,
                WorkerStopReason::TimedOut,
                $connectionName,
                $queue,
                $count,
                $lastJobProcessedAt,
            );
            throw $failure;
        } catch (\Laravel\Task\TaskCancelled $error) {
            if ($running()) throw $error;
            $reason = WorkerStopReason::Interrupted;
        } finally {
            if ($signals) {
                self::resetSignalHandlers();
                $this->interrupt = null;
            }
        }
        await $this->raiseSignalEvents();
        return await $this->stop(
            $status,
            $options,
            $reason,
            $connectionName,
            $queue,
            $count,
            $lastJobProcessedAt,
        );
    }

    public async function runNextJob(
        string $connectionName,
        dict<string, ProcessQueuedJob> $queues,
        WorkerOptions $options,
        ?(function(): bool) $running = null,
        ?(function(int): Awaitable<void>) $pause = null,
    ): Awaitable<void> {
        $options = clone $options;
        self::validateAttemptDefaults($options);
        $seconds = $options->sleep;
        $running ??= () ==> true;
        if (!$running()) return;
        if (await $this->allowsPolling($connectionName, $options)) {
            list($ready, $_paused) =
                await $this->readyQueues($connectionName, $queues, keyset[]);
            if (await self::processNext($ready, $running, $options)) return;
        }
        if (!$running()) return;
        if ($pause is nonnull) await $pause(self::milliseconds($seconds));
        else await $this->sleep($seconds);
    }

    public async function sleep(num $seconds): Awaitable<void> {
        await \HH\Asio\usleep(self::interval($seconds, 1000000));
    }

    protected async function daemonShouldRun(
        WorkerOptions $options,
        string $connectionName,
        string $queue,
    ): Awaitable<bool> {
        if (!await $this->allowsPolling($connectionName, $options))
            return false;
        if ($this->paused) return false;
        $events = $this->events;
        if ($options->once || $events is null) return true;
        $decision = await $events->until(
            new Looping($connectionName, $queue, clone $options),
        );
        return !($decision is EventDecision && $decision->isVeto());
    }

    /**
     * HHVM has no asynchronous signal delivery, so the daemon dispatches
     * pending signals between steps. Termination signals also call the
     * daemon's interrupt hook, which lets a tick scope cancel its sleep.
     * HHVM reserves SIGQUIT and SIGCONT, so SIGUSR1 resumes a paused worker.
     */
    protected function listenForSignals(
        ?string $connectionName = null,
        ?string $queue = null,
        ?WorkerOptions $options = null,
    ): void {
        foreach (vec[\SIGTERM, \SIGINT] as $signal) {
            \pcntl_signal($signal, (int $signal) ==> {
                $this->shouldQuit = true;
                $this->signalEvents[] = new WorkerInterrupted(
                    $signal,
                    $connectionName,
                    $queue,
                    $options is null ? null : clone $options,
                );
                $this->notifyJobOfSignal($signal);
                $interrupt = $this->interrupt;
                if ($interrupt is nonnull) $interrupt();
            });
        }
        \pcntl_signal(\SIGUSR2, (int $_) ==> {
            $this->paused = true;
            $this->signalEvents[] = new WorkerPausing(
                $connectionName,
                $queue,
                $options is null ? null : clone $options,
            );
        });
        \pcntl_signal(\SIGUSR1, (int $_) ==> {
            $this->paused = false;
            $this->signalEvents[] = new WorkerResuming(
                $connectionName,
                $queue,
                $options is null ? null : clone $options,
            );
        });
    }

    protected function supportsAsyncSignals(): bool {
        return \extension_loaded('pcntl') === true;
    }

    private static function resetSignalHandlers(): void {
        foreach (vec[\SIGTERM, \SIGINT, \SIGUSR2, \SIGUSR1] as $signal)
            \pcntl_signal($signal, \SIG_DFL);
    }

    private async function raiseSignalEvents(): Awaitable<void> {
        while ($this->signalEvents !== vec[]) {
            $events = $this->signalEvents;
            $this->signalEvents = vec[];
            foreach ($events as $event)
                await $this->dispatch($event);
        }
    }

    private async function allowsPolling(
        string $connectionName,
        WorkerOptions $options,
    ): Awaitable<bool> {
        if (await ($this->isPaused)($connectionName, null)) return false;
        if ($options->force) return true;
        $down = ($this->isDownForMaintenance)();
        if ($down is bool) return !$down;
        return !await $down;
    }

    private static function milliseconds(num $seconds): int {
        return self::interval($seconds, 1000);
    }

    private static function interval(num $seconds, int $units): int {
        $duration = $seconds * (float)$units;
        invariant(
            $duration >= 0.0 && $duration < (float)\PHP_INT_MAX,
            'Worker intervals must be nonnegative and fit in timer units',
        );
        return (int)$duration;
    }

    public function memoryExceeded(WorkerMemoryLimit $memoryLimit): bool {
        $limit = $memoryLimit is string && Str\ends_with($memoryLimit, '%')
            ? self::configuredMemoryMiB() * ((float)$memoryLimit / 100.0)
            : (int)$memoryLimit;
        return $limit > 0 && $this->currentMemoryUsage() >= $limit;
    }

    private static function configuredMemoryMiB(): float {
        $configured = \ini_get('memory_limit');
        if ($configured is int) return (float)$configured / 1048576.0;
        if (!($configured is string)) return 0.0;
        $quantity = Str\trim($configured);
        $bytes = (float)$quantity;
        if ($bytes <= 0.0) return 0.0;
        switch (Str\uppercase(Str\slice($quantity, -1))) {
            case 'G':
                return $bytes * 1024.0;
            case 'M':
                return $bytes;
            case 'K':
                return $bytes / 1024.0;
            default:
                return $bytes / 1048576.0;
        }
    }

    protected function currentMemoryUsage(): float {
        return (float)\memory_get_usage(true) / 1048576.0;
    }

    public async function stop(
        int $status = 0,
        ?WorkerOptions $options = null,
        ?WorkerStopReason $reason = null,
        ?string $connectionName = null,
        ?string $queue = null,
        ?int $jobsProcessed = null,
        ?num $lastJobProcessedAt = null,
    ): Awaitable<int> {
        await $this->dispatch(new WorkerStopping(
            $status,
            $options is null ? null : clone $options,
            $reason,
            $jobsProcessed,
            $lastJobProcessedAt,
            $this->currentMemoryUsage(),
            $connectionName,
            $queue,
        ));
        return $status;
    }

    private async function readyQueues(
        string $connectionName,
        dict<string, ProcessQueuedJob> $queues,
        keyset<string> $previouslyPaused,
    ): Awaitable<(vec<ProcessQueuedJob>, keyset<string>)> {
        $batch = $this->getPausedQueues;
        $pausedNames = null;
        if ($batch is nonnull)
            $pausedNames =
                keyset(await $batch($connectionName, Vec\keys($queues)));
        $ready = vec[];
        $paused = keyset[];
        foreach ($queues as $name => $process) {
            $wasPaused = C\contains($previouslyPaused, $name);
            if ($pausedNames is null)
                $isPaused = await ($this->isPaused)($connectionName, $name);
            else
                $isPaused = C\contains($pausedNames, $name);
            if ($isPaused) {
                $paused[] = $name;
                if (!$wasPaused) {
                    await $this->dispatch(
                        new WorkerQueuePaused($connectionName, $name),
                    );
                }
                continue;
            }
            $ready[] = $process;
            if ($wasPaused) {
                await $this->dispatch(
                    new WorkerQueueResumed($connectionName, $name),
                );
            }
        }
        return tuple($ready, $paused);
    }

    private async function dispatch(WorkerEvent $event): Awaitable<void> {
        $events = $this->events;
        if ($events is nonnull) {
            await $events->dispatchSafely($event, $failure ==> {
                \error_log($failure->getMessage());
            });
        }
    }

    private async function runAvailableJobs(
        vec<ProcessQueuedJob> $queues,
        int $slots,
        (function(): bool) $running,
        WorkerOptions $options,
    ): Awaitable<(int, ?float)> {
        $tasks = dict[];
        for ($i = 0; $i < $slots; $i++) {
            $tasks[$i] = async () ==> {
                try {
                    return (
                        await self::processNext($queues, $running, $options)
                    )
                        ? $this->currentTime()
                        : null;
                } catch (\Exception $error) {
                    if ($options->once || $options->stopWhenEmpty) throw $error;
                    \error_log($error->getMessage());
                    return null;
                }
            };
        }

        $results = await \Laravel\Task\Tasks::run($tasks, $slots);
        $count = 0;
        $lastJobProcessedAt = null;
        // The adapter reports a completed delivery as a bool. Sample that
        // completion before the other lanes finish their concurrent polls.
        foreach ($results as $completedAt) {
            if ($completedAt is null) continue;
            $count++;
            $lastJobProcessedAt =
                Math\maxva($lastJobProcessedAt ?? $completedAt, $completedAt);
        }
        return tuple($count, $lastJobProcessedAt);
    }

    private static async function processNext(
        vec<ProcessQueuedJob> $queues,
        (function(): bool) $running,
        WorkerOptions $options,
    ): Awaitable<bool> {
        foreach ($queues as $process) {
            if (!$running()) return false;
            if (await WorkerOptionsContext::work($options, $process))
                return true;
        }
        return false;
    }

    // Wall-clock seconds; Laravel reads hrtime, but job start times passed
    // in are wall-clock.
    protected function currentTime(): float {
        return (float)\microtime(true);
    }

    // Hack-only: the callback process() runs a job with, as Laravel's
    // Job::fire resolves and calls its handler.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function fireUsing(
        ?(function(Jobs\Job): Awaitable<void>) $fire,
    ): this {
        $this->fire = $fire;
        return $this;
    }

    // Hack-only: whether an exception stops the job's retries, as Laravel
    // asks the exception handler.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function shouldStopRetriesUsing(
        ?(function(\Throwable): bool) $callback,
    ): this {
        $this->shouldStopRetries = $callback;
        return $this;
    }

    // Hack-only: Laravel's runNextJob for a connection the caller opened
    // (Laravel resolves it from the manager): pop the next job and run it
    // through fireUsing's callback, or sleep when there is none. The job's
    // driver settles it afterwards.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function runNextJobOn(
        Queue $connection,
        string $queue,
        WorkerOptions $options,
    ): Awaitable<?Jobs\Job> {
        $job = await $this->getNextJob($connection, $queue);
        if ($job is null) {
            await $this->sleep($options->sleep);
            return null;
        }
        $this->jobsProcessed++;
        $this->registerTimeoutHandler(
            $connection->getConnectionName(),
            $queue,
            $job,
            $options,
        );
        await $this->runJob($job, $connection->getConnectionName(), $options);
        $this->resetTimeoutHandler();
        $this->lastJobProcessedAt = $this->currentTime();
        return $job;
    }

    // Register the worker timeout handler: start the job's cooperative
    // deadline, since HHVM cannot raise SIGALRM inside a running job.
    protected function registerTimeoutHandler(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        ?string $connectionName,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        ?string $queue,
        ?Jobs\Job $job,
        WorkerOptions $options,
    ): void {
        $timeout = $this->timeoutForJob($job, $options);
        if ($job is nonnull && $timeout > 0) $job->begin($timeout * 1000);
    }

    // Reset the worker timeout handler: a cooperative deadline ends with
    // its job, so there is no alarm to cancel.
    protected function resetTimeoutHandler(): void {}

    // Get the appropriate timeout for the given job.
    protected function timeoutForJob(
        ?Jobs\Job $job,
        WorkerOptions $options,
    ): int {
        return $job?->timeout() ?? $options->timeout ?? 0;
    }

    // Pause the worker for the current loop.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected async function pauseWorker(
        WorkerOptions $options,
        mixed $lastRestart,
        float $startTime = 0.0,
    ): Awaitable<?(int, WorkerStopReason)> {
        await $this->sleep($options->sleep > 0 ? $options->sleep : 1);
        return await $this->stopIfNecessary($options, $lastRestart, $startTime);
    }

    // Determine the exit code and reason to stop the process if necessary.
    protected async function stopIfNecessary(
        WorkerOptions $options,
        mixed $lastRestart,
        float $startTime = 0.0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?Jobs\Job $job = null,
    ): Awaitable<?(int, WorkerStopReason)> {
        if ($this->lostConnection)
            return tuple(self::EXIT_SUCCESS, WorkerStopReason::LostConnection);
        if ($this->shouldQuit)
            return tuple(self::EXIT_SUCCESS, WorkerStopReason::Interrupted);
        if ($this->memoryExceeded($options->memory))
            return tuple(
                self::$memoryExceededExitCode ?? self::EXIT_MEMORY_LIMIT,
                WorkerStopReason::MaxMemoryExceeded,
            );
        if (await $this->queueShouldRestart($lastRestart))
            return tuple(
                self::EXIT_SUCCESS,
                WorkerStopReason::ReceivedRestartSignal,
            );
        if ($options->stopWhenEmpty && $job is null)
            return tuple(self::EXIT_SUCCESS, WorkerStopReason::QueueEmpty);
        if (
            $options->stopWhenEmptyFor > 0 &&
            $job is null &&
            $this->currentTime() - ($this->lastJobProcessedAt ?? $startTime) >=
                $options->stopWhenEmptyFor
        )
            return tuple(self::EXIT_SUCCESS, WorkerStopReason::QueueEmptyFor);
        if (
            $options->maxTime > 0 &&
            $this->currentTime() - $startTime >= $options->maxTime
        )
            return tuple(self::EXIT_SUCCESS, WorkerStopReason::MaxTimeExceeded);
        if ($options->maxJobs > 0 && $this->jobsProcessed >= $options->maxJobs)
            return tuple(self::EXIT_SUCCESS, WorkerStopReason::MaxJobsExceeded);
        return null;
    }

    // Get the next job from the queue connection: the worker's popUsing
    // callback's, or the first unpaused queue's of the comma-separated
    // list.
    protected async function getNextJob(
        Queue $connection,
        string $queue,
    ): Awaitable<?Jobs\Job> {
        $pop = (string $queue) ==> $connection->pop($queue);
        $connectionName = $connection->getConnectionName();
        await $this->raiseBeforeJobPopEvent($connectionName, $queue);
        try {
            $callback = self::$popCallbacks[$this->name ?? ''] ?? null;
            if ($callback is nonnull) {
                $job = await $callback($pop, $queue);
                if ($job is nonnull)
                    await $this->raiseAfterJobPopEvent($connectionName, $job);
                return $job;
            }
            $queues = Str\split($queue, ',');
            $paused = await $this->getPausedQueues($connectionName, $queues);
            await $this->raisePausedQueueEvents($connectionName, $paused);
            foreach ($queues as $name) {
                if (C\contains($paused, $name)) continue;
                $job = await $pop($name);
                if ($job is nonnull) {
                    await $this->raiseAfterJobPopEvent($connectionName, $job);
                    return $job;
                }
            }
        } catch (\Exception $e) {
            $this->report($e, null);
            $this->stopWorkerIfLostConnection($e);
            await $this->sleep(1);
        }
        return null;
    }

    // Get the queues that are paused for the connection.
    protected async function getPausedQueues(
        string $connectionName,
        vec<string> $queues,
    ): Awaitable<vec<string>> {
        if (!self::$pausable) return vec[];
        $batch = $this->getPausedQueues;
        if ($batch is nonnull) return await $batch($connectionName, $queues);
        $manager = $this->manager;
        if ($manager is null) return vec[];
        return await $manager->getPausedQueues($connectionName, $queues);
    }

    // Raise the paused and resumed events for the queues whose state
    // changed.
    protected async function raisePausedQueueEvents(
        string $connectionName,
        vec<string> $paused,
    ): Awaitable<void> {
        foreach ($paused as $queue)
            if (!C\contains($this->pausedQueues, $queue))
                await $this->dispatch(
                    new WorkerQueuePaused($connectionName, $queue),
                );
        foreach ($this->pausedQueues as $queue)
            if (!C\contains($paused, $queue))
                await $this->dispatch(
                    new WorkerQueueResumed($connectionName, $queue),
                );
        $this->pausedQueues = $paused;
    }

    // Process the given job, reporting any exception it throws.
    protected async function runJob(
        Jobs\Job $job,
        string $connectionName,
        WorkerOptions $options,
    ): Awaitable<void> {
        $this->currentJob = $job;
        try {
            await $this->process($connectionName, $job, $options);
        } catch (\Exception $e) {
            $this->report($e, $job);
            $this->stopWorkerIfLostConnection($e);
        } finally {
            $this->currentJob = null;
        }
    }

    private function report(\Throwable $e, ?Jobs\Job $job): void {
        $callback = self::$reportCallback;
        if ($callback is nonnull) $callback($e, $job);
        else if (self::$reportJobExceptions) \error_log($e->getMessage());
    }

    // Stop the worker if the exception was caused by a lost connection.
    protected function stopWorkerIfLostConnection(\Throwable $e): void {
        if (self::$stopOnLostConnection && $this->causedByLostConnection($e))
            $this->lostConnection = true;
    }

    // Process the given job: run it unless it already exceeds its
    // attempts, and handle what it throws.
    public async function process(
        string $connectionName,
        Jobs\Job $job,
        WorkerOptions $options,
    ): Awaitable<void> {
        $exceptionOccurred = null;
        $duration = null;
        try {
            await $this->raiseBeforeJobEvent($connectionName, $job);
            $this->markJobAsFailedIfAlreadyExceedsMaxAttempts(
                $connectionName,
                $job,
                $options->maxTries ?? 0,
            );
            await $this->markJobAsFailedIfAlreadyExceedsMaxExceptions(
                $connectionName,
                $job,
            );
            if ($job->isDeleted()) {
                await $this->raiseAfterJobEvent($connectionName, $job);
                return;
            }
            $startedAt = $this->currentTime();
            try {
                $fire = $this->fire;
                if ($fire is null)
                    throw new \LogicException(
                        'The worker has no fireUsing() callback to run '.
                        $job->getName(),
                    );
                try {
                    await $fire($job);
                } catch (TimeoutExceededException $_) {
                    await $this->handleTimeout($connectionName, $job, $options);
                }
            } finally {
                $duration =
                    Math\round(($this->currentTime() - $startedAt) * 1000, 2);
            }
            await $this->raiseAfterJobEvent($connectionName, $job, $duration);
            if ($job->isReleased() && !$job->isDeleted())
                await $this->dispatch(
                    new JobReleased($connectionName, self::delivery($job)),
                );
        } catch (\Exception $e) {
            $exceptionOccurred = $e;
            await $this->handleJobException(
                $connectionName,
                $job,
                $options,
                $e,
            );
        } finally {
            $cache = $this->cache;
            if ($cache is nonnull && $job->uuid() is nonnull)
                await $cache->forget('job-processing:'.($job->uuid() ?? ''));
            await $this->dispatch(new JobAttempted(
                $connectionName,
                self::delivery($job),
                $exceptionOccurred,
                $duration,
                $this->peakMemoryUsage(),
            ));
        }
    }

    // Handle a job that ran past its cooperative deadline, as Laravel's
    // SIGALRM handler does: fail it if it may not run again, raise
    // JobTimedOut, and kill the worker unless killOnTimeout is off, in
    // which case the timeout is rethrown to the exception handling.
    private async function handleTimeout(
        string $connectionName,
        Jobs\Job $job,
        WorkerOptions $options,
    ): Awaitable<void> {
        $e = $this->timeoutExceededException($job);
        $this->markJobAsFailedIfWillExceedMaxAttempts(
            $connectionName,
            $job,
            $options->maxTries ?? 0,
            $e,
        );
        await $this->markJobAsFailedIfWillExceedMaxExceptions(
            $connectionName,
            $job,
            $e,
        );
        $this->markJobAsFailedIfItShouldFailOnTimeout(
            $connectionName,
            $job,
            $e,
        );
        await $this->dispatch(new JobTimedOut(
            $connectionName,
            self::delivery($job),
            (float)$this->timeoutForJob($job, $options),
        ));
        if (!self::$killOnTimeout) throw $e;
        await $this->kill(
            self::$timedOutExitCode ?? self::EXIT_ERROR,
            $options,
            WorkerStopReason::TimedOut,
            $connectionName,
            $job->getQueue(),
        );
    }

    // Handle an exception that occurred while the job was running: fail
    // it if it may not run again, or release it with its backoff, and
    // rethrow.
    protected async function handleJobException(
        string $connectionName,
        Jobs\Job $job,
        WorkerOptions $options,
        \Exception $e,
    ): Awaitable<void> {
        try {
            if (!$job->hasFailed()) {
                $this->markJobAsFailedIfWillExceedMaxAttempts(
                    $connectionName,
                    $job,
                    $options->maxTries ?? 0,
                    $e,
                );
                await $this->markJobAsFailedIfWillExceedMaxExceptions(
                    $connectionName,
                    $job,
                    $e,
                );
                $this->markJobAsFailedIfItShouldntBeRetried(
                    $connectionName,
                    $job,
                    $e,
                );
            }
            await $this->raiseExceptionOccurredJobEvent(
                $connectionName,
                $job,
                $e,
            );
        } finally {
            if (
                !$job->isDeleted() && !$job->isReleased() && !$job->hasFailed()
            ) {
                $backoff = $this->calculateBackoff($job, $options);
                $job->release($backoff);
                await $this->dispatch(new JobReleasedAfterException(
                    $connectionName,
                    self::delivery($job),
                    $backoff,
                    $e,
                ));
            }
        }
        throw $e;
    }

    // Mark the job as failed if it has already exceeded its attempts or
    // its retry window.
    protected function markJobAsFailedIfAlreadyExceedsMaxAttempts(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $connectionName,
        Jobs\Job $job,
        int $maxTries,
    ): void {
        $maxTries = $job->maxTries() ?? $maxTries;
        $retryUntil = $job->retryUntil();
        if ($retryUntil is nonnull && \time() <= $retryUntil) return;
        if (
            $retryUntil is null &&
            ($maxTries === 0 || $job->attempts() <= $maxTries)
        )
            return;
        $e = $this->maxAttemptsExceededException($job);
        $this->failJob($job, $e);
        throw $e;
    }

    // Mark the job as failed if the previous attempt crashed and the job
    // has used up its exceptions.
    protected async function markJobAsFailedIfAlreadyExceedsMaxExceptions(
        string $connectionName,
        Jobs\Job $job,
    ): Awaitable<void> {
        $cache = $this->cache;
        $uuid = $job->uuid();
        if (
            $cache is null ||
            ($job->payload()['countCrashesAsExceptions'] ?? false) !== true ||
            $uuid is null ||
            $job->maxExceptions() is null
        )
            return;
        if (await $cache->add('job-processing:'.$uuid, true, 86400)) return;
        $e = $this->maxAttemptsExceededException($job);
        await $this->markJobAsFailedIfWillExceedMaxExceptions(
            $connectionName,
            $job,
            $e,
        );
        if ($job->hasFailed()) throw $e;
    }

    // Mark the job as failed if it will exceed its attempts or retry
    // window.
    protected function markJobAsFailedIfWillExceedMaxAttempts(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $connectionName,
        Jobs\Job $job,
        int $maxTries,
        \Throwable $e,
    ): void {
        $maxTries = $job->maxTries() ?? $maxTries;
        $retryUntil = $job->retryUntil();
        if ($retryUntil is nonnull && $retryUntil <= \time())
            $this->failJob($job, $e);
        if (
            $retryUntil is null &&
            $maxTries > 0 &&
            $job->attempts() >= $maxTries
        )
            $this->failJob($job, $e);
    }

    // Mark the job as failed if it will exceed its maximum exceptions.
    protected async function markJobAsFailedIfWillExceedMaxExceptions(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $connectionName,
        Jobs\Job $job,
        \Throwable $e,
    ): Awaitable<void> {
        $cache = $this->cache;
        $uuid = $job->uuid();
        $maxExceptions = $job->maxExceptions();
        if ($cache is null || $uuid is null || $maxExceptions is null) return;
        $key = 'job-exceptions:'.$uuid;
        if ((await $cache->get($key)) is null)
            await $cache->put($key, 0, 86400);
        $count = await $cache->increment($key);
        if ($count is int && $maxExceptions <= $count) {
            await $cache->forget($key);
            $this->failJob($job, $e);
        }
    }

    // Mark the job as failed if the exception says it should not be
    // retried.
    protected function markJobAsFailedIfItShouldntBeRetried(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $connectionName,
        Jobs\Job $job,
        \Throwable $e,
    ): void {
        $shouldStop = $this->shouldStopRetries;
        if ($shouldStop is nonnull && $shouldStop($e)) $this->failJob($job, $e);
    }

    // Mark the job as failed if it should fail on timeout.
    protected function markJobAsFailedIfItShouldFailOnTimeout(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $connectionName,
        Jobs\Job $job,
        \Throwable $e,
    ): void {
        if ($job->shouldFailOnTimeout()) $this->failJob($job, $e);
    }

    // Mark the given job as failed.
    protected function failJob(Jobs\Job $job, \Throwable $e): void {
        $job->fail($e);
    }

    // Calculate the backoff for the given job: its backoff for this
    // attempt, or the last one listed.
    protected function calculateBackoff(
        Jobs\Job $job,
        WorkerOptions $options,
    ): int {
        $backoff = $job->backoff() is nonnull
            ? Str\split($job->backoff() ?? '', ',')
            : Vec\map($options->backoff, $seconds ==> (string)$seconds);
        if ($backoff === vec[]) return 0;
        return (int)($backoff[$job->attempts() - 1] ?? C\lastx($backoff));
    }

    // Raise the worker starting event.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function raiseWorkerStartingEvent(
        string $connectionName,
        string $queue,
        WorkerOptions $options,
    ): Awaitable<void> {
        return $this->dispatch(
            new WorkerStarting($connectionName, $queue, clone $options),
        );
    }

    // Raise the before job has been popped event.
    protected function raiseBeforeJobPopEvent(
        string $connectionName,
        ?string $queue = null,
    ): Awaitable<void> {
        return $this->dispatch(new JobPopping($connectionName, $queue));
    }

    // Raise the after job has been popped event.
    protected function raiseAfterJobPopEvent(
        string $connectionName,
        Jobs\Job $job,
    ): Awaitable<void> {
        return $this->dispatch(
            new JobPopped($connectionName, self::delivery($job)),
        );
    }

    // Raise the before queue job event.
    protected function raiseBeforeJobEvent(
        string $connectionName,
        Jobs\Job $job,
    ): Awaitable<void> {
        return $this->dispatch(
            new JobProcessing($connectionName, self::delivery($job)),
        );
    }

    // Raise the after queue job event.
    protected function raiseAfterJobEvent(
        string $connectionName,
        Jobs\Job $job,
        ?float $duration = null,
    ): Awaitable<void> {
        return $this->dispatch(
            new JobProcessed($connectionName, self::delivery($job), $duration),
        );
    }

    // Raise the exception occurred queue job event.
    protected function raiseExceptionOccurredJobEvent(
        string $connectionName,
        Jobs\Job $job,
        \Throwable $e,
    ): Awaitable<void> {
        return $this->dispatch(
            new JobExceptionOccurred($connectionName, self::delivery($job), $e),
        );
    }

    // The delivery an event reports for a job.
    private static function delivery(Jobs\Job $job): \Hacklar\JobDelivery {
        return shape(
            'id' => $job->getJobId(),
            'name' => $job->getName(),
            'queue' => $job->getQueue(),
            'attempts' => $job->attempts(),
        );
    }

    // Determine if the queue worker should restart.
    protected async function queueShouldRestart(
        mixed $lastRestart,
    ): Awaitable<bool> {
        if (!self::$restartable) return false;
        return await $this->getTimestampOfLastQueueRestart() !== $lastRestart;
    }

    // Get the last queue restart timestamp, or null: the cache's
    // illuminate:queue:restart, or the restart callback's generation.
    protected async function getTimestampOfLastQueueRestart(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connectionName = null,
    ): Awaitable<mixed> {
        if (!self::$restartable) return null;
        $cache = $this->cache;
        if ($cache is nonnull)
            return await $cache->get('illuminate:queue:restart');
        return await ($this->restartGeneration)($connectionName ?? '', null);
    }

    // Notify the current job of the given signal, when its command is
    // Interruptible: the currentCommand a fireUsing callback set, where
    // Laravel reads CallQueuedHandler's running command.
    protected function notifyJobOfSignal(int $signal): void {
        $job = $this->currentJob;
        $handler = $this->currentCommand;
        if ($job is null || $handler is null) return;
        $handler->interrupted($signal);
        $this->signalEvents[] = new Events\JobInterrupted(
            $job->getConnectionName(),
            self::delivery($job),
            $signal,
        );
    }

    // Kill the process: raise WorkerStopping, call the killUsing
    // callback, and exit with the status.
    public async function kill(
        int $status = 0,
        ?WorkerOptions $options = null,
        ?WorkerStopReason $reason = null,
        ?string $connectionName = null,
        ?string $queue = null,
    ): Awaitable<void> {
        await $this->stop(
            $status,
            $options,
            $reason,
            $connectionName,
            $queue,
            $this->jobsProcessed,
            $this->lastJobProcessedAt,
        );
        $callback = self::$killCallback;
        if ($callback is nonnull) {
            $callback($status);
            return;
        }
        exit($status);
    }

    // Create an instance of MaxAttemptsExceededException.
    protected function maxAttemptsExceededException(
        Jobs\Job $job,
    ): MaxAttemptsExceededException {
        return MaxAttemptsExceededException::forJob($job);
    }

    // Create an instance of TimeoutExceededException.
    protected function timeoutExceededException(
        Jobs\Job $job,
    ): TimeoutExceededException {
        return TimeoutExceededException::forJob($job);
    }

    // Set the cache repository implementation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setCache(\Illuminate\Contracts\Cache\Repository $cache): this {
        $this->cache = $cache;
        return $this;
    }

    // Set the name of the worker.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setName(string $name): this {
        $this->name = $name;
        return $this;
    }

    // Register a callback to be executed to pick jobs; null removes it.
    public static function popUsing(
        string $workerName,
        ?WorkerPopCallback $callback,
    ): void {
        if ($callback is null) unset(self::$popCallbacks[$workerName]);
        else self::$popCallbacks[$workerName] = $callback;
    }

    // Register a callback to be executed when killing the worker. A
    // killed worker returns after the callback instead of exiting.
    public static function killUsing(?(function(int): void) $callback): void {
        self::$killCallback = $callback;
    }

    // Register a callback to be executed when reporting job exceptions.
    public static function reportUsing(
        ?(function(\Throwable, ?Jobs\Job): void) $callback,
    ): void {
        self::$reportCallback = $callback;
    }

    // Get the queue manager instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getManager(): ?QueueManager {
        return $this->manager;
    }

    // Set the queue manager instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setManager(QueueManager $manager): void {
        $this->manager = $manager;
    }

    // Get the peak memory usage of the process, in megabytes.
    protected function peakMemoryUsage(): float {
        return (float)\memory_get_peak_usage(true) / 1048576.0;
    }

    // Rejects negative or out-of-range timeout, tries and backoff values.
    private static function validateAttemptDefaults(
        WorkerOptions $options,
    ): void {
        $timeout = $options->timeout;
        $tries = $options->maxTries;
        invariant(
            ($timeout is null || ($timeout >= 0 && $timeout <= 2147483647)) &&
                ($tries is null || ($tries >= 0 && $tries <= 2147483647)),
            'Invalid worker attempt defaults',
        );
        foreach ($options->backoff as $seconds)
            invariant(
                $seconds >= 0 && $seconds <= 2147483647,
                'Invalid worker backoff delay',
            );
    }
}
