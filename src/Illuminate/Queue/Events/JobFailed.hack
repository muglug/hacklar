namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

final class JobFailed {
    public function __construct(
        public string $connectionName,
        public JobDelivery $job,
        public \Throwable $exception,
    ) {}
}
