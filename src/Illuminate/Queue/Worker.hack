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

final class Worker {
    const int EXIT_SUCCESS = 0;
    const int EXIT_ERROR = 1;
    const int EXIT_MEMORY_LIMIT = 12;

    public bool $shouldQuit = false;
    public bool $paused = false;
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
        $options->validateAttemptDefaults();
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
        $options->validateAttemptDefaults();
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
        int $status = self::EXIT_SUCCESS,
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
}
