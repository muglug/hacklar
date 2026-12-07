namespace Hacklar\Queue\Events;

final class WorkerQueueResumed {
    public function __construct(
        public string $connectionName,
        public string $queue,
    ) {}
}
