namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

final class JobReleasedAfterException {
    public function __construct(
        public string $connectionName,
        public JobDelivery $job,
        public ?int $backoff = null,
        public ?\Throwable $exception = null,
    ) {}
}
