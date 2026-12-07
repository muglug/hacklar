namespace Illuminate\Queue\Events;

final class QueueResumed {
    public function __construct(
        public string $connection,
        public string $queue,
    ) {}
}
