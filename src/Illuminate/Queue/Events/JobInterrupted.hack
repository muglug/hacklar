namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

/**
 * Laravel's event for a running Interruptible job told of a termination
 * signal the worker received. The job is the claimed delivery.
 */
final class JobInterrupted {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $connectionName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public JobDelivery $job,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public int $signal,
    ) {}
}
