namespace Illuminate\Queue\Events;

use type Illuminate\Queue\WorkerOptions;

final class Looping {
    public function __construct(
        public string $connectionName,
        public string $queue,
        public ?WorkerOptions $workerOptions = null,
    ) {}
}
