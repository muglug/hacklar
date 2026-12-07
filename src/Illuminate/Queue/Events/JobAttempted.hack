namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

final class JobAttempted {
    public function __construct(
        public string $connectionName,
        public JobDelivery $job,
        public ?\Throwable $exception = null,
        public ?float $duration = null,
        public ?float $memoryUsage = null,
    ) {}

    public function successful(): bool {
        return $this->exception is null;
    }
}
