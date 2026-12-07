namespace Hacklar;

use namespace HH\Lib\Math;
use type Hacklar\Events\Dispatcher;
use type Hacklar\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobFailed,
    JobPopped,
    JobPopping,
    JobProcessed,
    JobProcessing,
    JobReleased,
    JobReleasedAfterException,
};
use type Hacklar\Queue\WorkerEvent;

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

    public async function settled(JobDecision $decision): Awaitable<void> {
        $job = $this->delivery();
        $kind = $decision['disposition'];
        $failure = $decision['failure'];
        if ($failure is null) {
            await $this->dispatch(
                new JobProcessed($this->connection, $job, $this->duration),
            );
            if ($kind === JobDisposition::POSTPONED) {
                await $this->dispatch(new JobReleased($this->connection, $job));
            }
            return;
        }
        if ($kind === JobDisposition::FAILED) {
            await $this->dispatch(
                new JobFailed($this->connection, $job, $failure),
            );
        }
        await $this->dispatch(
            new JobExceptionOccurred($this->connection, $job, $failure),
        );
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
                (float)\memory_get_peak_usage(true) / 1048576.0,
            ),
        );
    }
}
