namespace Hacklar\Queue\Events;

use type Hacklar\Queue\QueuePauseDuration;

final class QueuePaused {
    public function __construct(
        public string $connection,
        public string $queue,
        public ?QueuePauseDuration $ttl = null,
    ) {}
}
