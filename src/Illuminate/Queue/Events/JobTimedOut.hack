namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

final class JobTimedOut {
    public function __construct(
        public string $connectionName,
        public JobDelivery $job,
        public ?float $timeout = null,
    ) {}
}
