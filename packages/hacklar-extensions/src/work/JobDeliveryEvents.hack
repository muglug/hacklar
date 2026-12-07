namespace Hacklar;

use namespace HH\Lib\Math;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobFailed,
    JobPopped,
    JobPopping,
    JobProcessed,
    JobProcessing,
    JobReleased,
    JobReleasedAfterException,
    JobTimedOut,
};
use type Illuminate\Queue\WorkerEvent;

type JobDelivery = shape(
    'id' => string,
    'name' => string,
    'queue' => string,
    'attempts' => int,
);

final class JobDeliveryEvents {
    private ?JobDelivery $job = null;
    private bool $processing = false;
    private ?\Throwable $failure = null;
    private ?int $startedAt = null;
    private ?float $duration = null;

    public function __construct(
        private Dispatcher<WorkerEvent> $events,
        private string $connection,
        private string $queue,
    ) {}

    public static function synchronous(
        Dispatcher<WorkerEvent> $events,
        string $queue,
        string $id,
        string $name,
        int $attempts,
    ): JobDeliveryEvents {
        $delivery = new self($events, 'sync', $queue);
        $delivery->job = shape(
            'id' => $id,
            'name' => $name,
            'queue' => $queue,
            'attempts' => $attempts,
        );
        return $delivery;
    }

    private function dispatch(WorkerEvent $event): Awaitable<void> {
        return $this->events->dispatchSafely($event, $failure ==> {
            \error_log($failure->getMessage());
        });
    }

    private function delivery(): JobDelivery {
        $job = $this->job;
        invariant($job is nonnull, 'Expected a claimed queue delivery');
        return $job;
    }

    public function popping(): Awaitable<void> {
        return $this->dispatch(new JobPopping($this->connection, $this->queue));
    }

    public function popped(QueueJob $job): Awaitable<void> {
        $delivery = shape(
            'id' => $job['id'],
            'name' => $job['name'],
            'queue' => $this->queue,
            'attempts' => $job['attempts'] ?? 1,
        );
        $this->job = $delivery;
        return $this->dispatch(new JobPopped($this->connection, $delivery));
    }

    public function processing(): Awaitable<void> {
        $this->processing = true;
        return $this->dispatch(
            new JobProcessing($this->connection, $this->delivery()),
        );
    }

    public function start(): void {
        $this->startedAt = \clock_gettime_ns(\CLOCK_MONOTONIC);
    }

    public function finish(): void {
        $startedAt = $this->startedAt;
        if ($startedAt is nonnull) {
            $this->duration = Math\round(
                (\clock_gettime_ns(\CLOCK_MONOTONIC) - $startedAt) / 1000000,
                2,
            );
        }
    }

    public function recordFailure(?\Throwable $failure): void {
        $this->failure = $failure;
    }

    public async function measure<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $this->start();
        try {
            return await $work();
        } finally {
            $this->finish();
        }
    }

    public function processed(): Awaitable<void> {
        return $this->dispatch(
            new JobProcessed(
                $this->connection,
                $this->delivery(),
                $this->duration,
            ),
        );
    }

    public function exceptionOccurred(\Throwable $failure): Awaitable<void> {
        $this->recordFailure($failure);
        return $this->dispatch(
            new JobExceptionOccurred(
                $this->connection,
                $this->delivery(),
                $failure,
            ),
        );
    }

    public function failed(\Throwable $failure): Awaitable<void> {
        return $this->dispatch(
            new JobFailed($this->connection, $this->delivery(), $failure),
        );
    }

    public async function completeSynchronous(): Awaitable<void> {
        try {
            if ($this->failure is null) await $this->processed();
        } finally {
            await $this->attempted();
        }
    }

    public async function settled(JobDecision $decision): Awaitable<void> {
        $job = $this->delivery();
        $kind = $decision['disposition'];
        $failure = $decision['failure'];
        if ($failure is null) {
            await $this->processed();
            if ($kind === JobDisposition::POSTPONED) {
                await $this->dispatch(new JobReleased($this->connection, $job));
            }
            return;
        }
        if ($kind === JobDisposition::FAILED) {
            await $this->failed($failure);
        }
        $timeout = $decision['timeout_ms'] ?? null;
        if ($timeout is nonnull) {
            await $this->dispatch(
                new JobTimedOut($this->connection, $job, $timeout / 1000.0),
            );
        }
        await $this->exceptionOccurred($failure);
        if ($kind === JobDisposition::POSTPONED) {
            await $this->dispatch(
                new JobReleasedAfterException(
                    $this->connection,
                    $job,
                    $decision['backoff'] ?? null,
                    $failure,
                ),
            );
        }
    }

    public async function attempted(): Awaitable<void> {
        if (!$this->processing) return;
        await $this->dispatch(
            new JobAttempted(
                $this->connection,
                $this->delivery(),
                $this->failure,
                $this->duration,
                $this->connection === 'sync'
                    ? null
                    : (float)\memory_get_peak_usage(true) / 1048576.0,
            ),
        );
    }
}
