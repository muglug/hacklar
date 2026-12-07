namespace Illuminate\Queue\Events;

use type Illuminate\Queue\QueuePauseDuration;

final class QueuePaused {
    public function __construct(
        public string $connection,
        public string $queue,
        public ?QueuePauseDuration $ttl = null,
    ) {}
}
