namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

final class JobPopped {
    public function __construct(
        public string $connectionName,
        public JobDelivery $job,
    ) {}
}
