namespace Illuminate\Queue\Events;

// queue:monitor found a queue holding more jobs than its threshold.
final class QueueBusy {
    public function __construct(
        public string $connectionName,
        public string $queue,
        public int $size,
    ) {}
}
