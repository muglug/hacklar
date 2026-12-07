namespace Hacklar\Queue\Events;

use type Hacklar\Queue\WorkerOptions;

final class WorkerResuming {
    public function __construct(
        public ?string $connectionName = null,
        public ?string $queue = null,
        public ?WorkerOptions $workerOptions = null,
    ) {}
}
