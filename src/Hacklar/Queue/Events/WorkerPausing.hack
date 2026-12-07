namespace Hacklar\Queue\Events;

use type Hacklar\Queue\WorkerOptions;

final class WorkerPausing {
    public function __construct(
        public ?string $connectionName = null,
        public ?string $queue = null,
        public ?WorkerOptions $workerOptions = null,
    ) {}
}
