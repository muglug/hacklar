namespace Illuminate\Queue;

use namespace HH\Lib\{Math, Vec};

type ProcessQueuedJob = (function(): Awaitable<bool>);

final class Worker {
    public function __construct(
        private (function(): bool) $isDownForMaintenance,
        private (function(string, ?string): Awaitable<bool>) $isPaused,
        private (function(
            string,
            ?string,
        ): Awaitable<mixed>) $restartGeneration,
    ) {}

    public async function daemon(
        string $connectionName,
        dict<string, ProcessQueuedJob> $queues,
        WorkerOptions $options,
        (function(): bool) $running,
        (function(int): Awaitable<void>) $pause,
        ?float $startedAt = null,
    ): Awaitable<void> {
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
            $options->maxJobs >= 0 && $options->maxTime >= 0,
            'Worker limits must be nonnegative',
        );
        $sleepMillis = (int)$sleep;
        $deadline = ($startedAt ?? (float)\microtime(true)) + $options->maxTime;
        $scopes = Vec\concat(vec[null], Vec\keys($queues));
        $generations = () ==> Vec\map_async(
            $scopes,
            $name ==> ($this->restartGeneration)($connectionName, $name),
        );

        $started = await $generations();
        $count = 0;
        while ($running()) {
            $ran = 0;
            $paused = await ($this->isPaused)($connectionName, null);
            if (!$paused && !($this->isDownForMaintenance)()) {
                $ready = vec[];
                foreach ($queues as $name => $process) {
                    if (!await ($this->isPaused)($connectionName, $name)) {
                        $ready[] = $process;
                    }
                }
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
                $ran = await $this->runAvailableJobs(
                    $ready,
                    $slots,
                    $running,
                    $options->once || $options->stopWhenEmpty,
                );
            }
            $count += $ran;
            if (
                $options->once ||
                ($options->stopWhenEmpty && $ran === 0) ||
                ($options->maxJobs > 0 && $count >= $options->maxJobs)
            ) return;

            $remaining = $options->maxTime === 0
                ? $sleepMillis
                : (int)(1000 * ($deadline - (float)\microtime(true)));
            if ($options->maxTime > 0 && $remaining <= 0) return;
            if ($ran === 0) await $pause(Math\minva($remaining, $sleepMillis));
            if ($options->maxTime > 0 && (float)\microtime(true) >= $deadline)
                return;
            if ((await $generations()) !== $started) return;
        }
    }

    private async function runAvailableJobs(
        vec<ProcessQueuedJob> $queues,
        int $slots,
        (function(): bool) $running,
        bool $failFast,
    ): Awaitable<int> {
        $tasks = dict[];
        for ($i = 0; $i < $slots; $i++) {
            $tasks[$i] = async () ==> {
                try {
                    foreach ($queues as $process) {
                        if (!$running()) return false;
                        if (await $process()) return true;
                    }
                    return false;
                } catch (\Exception $error) {
                    if ($failFast) throw $error;
                    \error_log($error->getMessage());
                    return false;
                }
            };
        }

        $results = await \Lara\Tasks::run($tasks, $slots);
        $count = 0;
        foreach ($results as $processed) {
            if ($processed) $count++;
        }
        return $count;
    }
}
