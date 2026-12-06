namespace Illuminate\Queue;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\{
    WorkerIdle,
    WorkerQueuePaused,
    WorkerQueueResumed,
    WorkerStarting,
    WorkerStopping,
};

type ProcessQueuedJob = (function(): Awaitable<bool>);
case type WorkerEvent = WorkerStarting
    | WorkerIdle
    | WorkerQueuePaused
    | WorkerQueueResumed
    | WorkerStopping;

final class Worker {
    const int EXIT_SUCCESS = 0;
    const int EXIT_ERROR = 1;
    const int EXIT_MEMORY_LIMIT = 12;

    public function __construct(
        private (function(): bool) $isDownForMaintenance,
        private (function(string, ?string): Awaitable<bool>) $isPaused,
        private (function(
            string,
            ?string,
        ): Awaitable<mixed>) $restartGeneration,
        private ?Dispatcher<WorkerEvent> $events = null,
    ) {}

    /* HAKANA_IGNORE[UnusedReturnValue] Expose the status to standalone workers. */
    public async function daemon(
        string $connectionName,
        dict<string, ProcessQueuedJob> $queues,
        WorkerOptions $options,
        (function(): bool) $running,
        (function(int): Awaitable<void>) $pause,
        ?float $startedAt = null,
    ): Awaitable<int> {
        $options = clone $options;
        $sleep = $options->sleep * 1000.0;
        invariant(
            $sleep >= 0.0 && $sleep < (float)\PHP_INT_MAX,
            'Worker sleep must be nonnegative and fit in milliseconds',
        );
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
        $sleepMillis = (int)$sleep;
        $startTime = $startedAt ?? (float)\microtime(true);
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

        try {
            while (true) {
                if (!$running()) {
                    $reason = WorkerStopReason::Interrupted;
                    break;
                }
                $ran = 0;
                $paused = await ($this->isPaused)($connectionName, null);
                if (!$paused && !($this->isDownForMaintenance)()) {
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
                        $running,
                        $options->once || $options->stopWhenEmpty,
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
                if ($options->stopWhenEmpty && $ran === 0) {
                    $reason = WorkerStopReason::QueueEmpty;
                    break;
                }
                if ($options->maxJobs > 0 && $count >= $options->maxJobs) {
                    $reason = WorkerStopReason::MaxJobsExceeded;
                    break;
                }

                $idleDeadline = $ran === 0 && $options->stopWhenEmptyFor > 0
                    ? ($lastJobProcessedAt ?? $startTime) +
                    $options->stopWhenEmptyFor
                    : null;
                $now = (float)\microtime(true);
                $remaining = $options->maxTime === 0
                    ? $sleepMillis
                    : (int)(1000 * ($deadline - $now));
                if (
                    $options->maxTime > 0 &&
                    $remaining <= 0 &&
                    ($idleDeadline is null || $now < $idleDeadline)
                ) {
                    $reason = WorkerStopReason::MaxTimeExceeded;
                    break;
                }
                if ($ran === 0) {
                    await $pause(
                        Math\minva(Math\maxva($remaining, 0), $sleepMillis),
                    );
                }

                $now = (float)\microtime(true);
                $emptyFor = $idleDeadline is nonnull && $now >= $idleDeadline;
                if ($emptyFor && !$running()) {
                    $reason = WorkerStopReason::Interrupted;
                    break;
                }
                if (!$emptyFor && $options->maxTime > 0 && $now >= $deadline) {
                    $reason = WorkerStopReason::MaxTimeExceeded;
                    break;
                }
                if ((await $generations()) !== $started) {
                    $reason = WorkerStopReason::ReceivedRestartSignal;
                    break;
                }
                if ($emptyFor) {
                    $reason = WorkerStopReason::QueueEmptyFor;
                    break;
                }
            }
        } catch (\Hacklar\TaskCancelled $error) {
            if ($running()) throw $error;
            $reason = WorkerStopReason::Interrupted;
        }
        return await $this->stop(
            self::EXIT_SUCCESS,
            $options,
            $reason,
            $connectionName,
            $queue,
            $count,
            $lastJobProcessedAt,
        );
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
            (float)\memory_get_usage(true) / 1024 / 1024,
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
        $ready = vec[];
        $paused = keyset[];
        foreach ($queues as $name => $process) {
            $wasPaused = C\contains($previouslyPaused, $name);
            if (await ($this->isPaused)($connectionName, $name)) {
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
        bool $failFast,
    ): Awaitable<(int, ?float)> {
        $tasks = dict[];
        for ($i = 0; $i < $slots; $i++) {
            $tasks[$i] = async () ==> {
                try {
                    foreach ($queues as $process) {
                        if (!$running()) return null;
                        if (await $process()) return (float)\microtime(true);
                    }
                    return null;
                } catch (\Exception $error) {
                    if ($failFast) throw $error;
                    \error_log($error->getMessage());
                    return null;
                }
            };
        }

        $results = await \Hacklar\Tasks::run($tasks, $slots);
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
}
