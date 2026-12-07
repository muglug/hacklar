namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

final class JobReleased {
    public function __construct(
        public string $connectionName,
        public JobDelivery $job,
    ) {}
}
