namespace Illuminate\Queue\Events;

use type Illuminate\Queue\WorkerOptions;

final class WorkerResuming {
    public function __construct(
        public ?string $connectionName = null,
        public ?string $queue = null,
        public ?WorkerOptions $workerOptions = null,
    ) {}
}
