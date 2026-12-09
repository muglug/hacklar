namespace HackCompat\Bus;

/**
 * The parts of a unique job that Illuminate\Bus\UniqueLock reads. Laravel's
 * lock duck-types the job object (uniqueId, uniqueFor, uniqueVia and
 * displayName methods or properties, the UniqueFor attribute) and records
 * the lock owner on jobs that use Queueable. Hack jobs are named bus
 * commands, so the lock takes this descriptor, which always records the
 * owner. $job is the job's class (or bus command name); $displayName is
 * set only for jobs that have Laravel's displayName() method.
 */
final class UniqueJob {
    // The owner of the unique job lock.
    public string $uniqueLockOwner = '';

    public function __construct(
        public string $job,
        public string $uniqueId = '',
        public int $uniqueFor = 0,
        public ?\Illuminate\Cache\Repository $uniqueVia = null,
        public ?string $displayName = null,
    ) {}

}
