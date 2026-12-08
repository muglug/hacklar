namespace Illuminate\Queue\Events;

use type Hacklar\JobDelivery;

/**
 * Laravel's event for a debounced job that a newer dispatch superseded,
 * so the worker skipped it. The job is the claimed delivery and the
 * command is the job's name, where Laravel passes the queue job and the
 * unserialized command object.
 */
final class JobDebounced {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $connectionName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public JobDelivery $job,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $command,
    ) {}
}
