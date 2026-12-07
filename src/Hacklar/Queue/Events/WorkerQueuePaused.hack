namespace Hacklar\Queue\Events;

final class WorkerQueuePaused {
    public function __construct(
        public string $connectionName,
        public string $queue,
    ) {}
}
