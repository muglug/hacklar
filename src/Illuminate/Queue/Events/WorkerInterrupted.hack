namespace Illuminate\Queue\Events;

use type Illuminate\Queue\WorkerOptions;

final class WorkerInterrupted {
    public function __construct(
        public int $signal,
        public ?string $connectionName = null,
        public ?string $queue = null,
        public ?WorkerOptions $workerOptions = null,
    ) {}
}
