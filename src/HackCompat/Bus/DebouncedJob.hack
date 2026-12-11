namespace HackCompat\Bus;

/**
 * The parts of a debounced job that Illuminate\Bus\DebounceLock reads.
 * Laravel's lock duck-types the job object (debounceId, debounceVia and
 * displayName methods or properties, and the DebounceFor attribute with
 * its maxWait); Hack jobs are named bus commands, so the lock takes this
 * descriptor. $job is the job's class (or bus command name); $displayName
 * is set only for jobs that have Laravel's displayName() method.
 */
final class DebouncedJob {
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        public string $job,
        public string $debounceId = '',
        public ?int $debounceFor = null,
        public ?int $maxWait = null,
        public ?\Illuminate\Cache\Repository $debounceVia = null,
        public ?string $displayName = null,
    ) {}

}
