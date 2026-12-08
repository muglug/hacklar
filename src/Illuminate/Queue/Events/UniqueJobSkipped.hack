namespace Illuminate\Queue\Events;

/**
 * Laravel's event for a unique job that was not dispatched because its
 * unique lock is held. The job is the lock descriptor Illuminate\Bus\UniqueLock
 * takes (HackCompat\Bus\UniqueJob), where Laravel passes the job object.
 * Listeners subscribe through the container-bound
 * HackCompat\Queue\UniqueJobEvents holder.
 */
final class UniqueJobSkipped {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \HackCompat\Bus\UniqueJob $job,
    ) {}
}
