namespace Illuminate\Queue\Events;

use type Hacklar\JobEnqueueEvents;

final class JobQueued {
    public function __construct(
        public string $connectionName,
        public string $queue,
        public string $id,
        public string $job,
        public string $payload,
        public int $delay,
    ) {}

    public function payload(): mixed {
        return JobEnqueueEvents::decodePayload($this->payload);
    }
}
