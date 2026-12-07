namespace Illuminate\Queue\Events;

use type Hacklar\{FailedJob, JobEnqueueEvents};

final class JobRetryRequested {
    public function __construct(public FailedJob $job) {}

    public function payload(): mixed {
        $payload = $this->job->payload;
        return
            $payload is null ? null : JobEnqueueEvents::decodePayload($payload);
    }
}
