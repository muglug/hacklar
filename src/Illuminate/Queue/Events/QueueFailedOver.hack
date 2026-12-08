namespace Illuminate\Queue\Events;

// A failover queue could not push to a connection and moved on.
final class QueueFailedOver {
    public function __construct(
        public ?string $connectionName,
        // The name of the job being pushed.
        public string $command,
        public \Throwable $exception,
    ) {}
}
