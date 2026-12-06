namespace Illuminate\Queue\Events;

use type Illuminate\Queue\{WorkerOptions, WorkerStopReason};

final class WorkerStopping {
    public function __construct(
        public int $status = 0,
        public ?WorkerOptions $workerOptions = null,
        public ?WorkerStopReason $reason = null,
        public ?int $jobsProcessed = null,
        public ?num $lastJobProcessedAt = null,
        public ?num $memoryUsage = null,
        public ?string $connectionName = null,
        public ?string $queue = null,
    ) {}
}
