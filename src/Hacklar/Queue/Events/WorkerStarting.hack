namespace Hacklar\Queue\Events;

use type Hacklar\Queue\WorkerOptions;

final class WorkerStarting {
    public function __construct(
        public string $connectionName,
        public string $queue,
        public WorkerOptions $workerOptions,
    ) {}
}
