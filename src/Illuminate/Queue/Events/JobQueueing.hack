namespace Illuminate\Queue\Events;

use type Hacklar\JobEnqueueEvents;

final class JobQueueing {
    public function __construct(
        public string $connectionName,
        public string $queue,
        public string $job,
        public string $payload,
        public int $delay,
    ) {}

    public function payload(): mixed {
        return JobEnqueueEvents::decodePayload($this->payload);
    }
}
