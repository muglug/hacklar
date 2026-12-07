namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

final class JobProcessed {
    public function __construct(
        public string $connectionName,
        public JobDelivery $job,
        public ?float $duration = null,
    ) {}
}
