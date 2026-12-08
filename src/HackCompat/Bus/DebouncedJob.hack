namespace HackCompat\Bus;

/**
 * The parts of a debounced job that Illuminate\Bus\DebounceLock reads.
 * Laravel's lock duck-types the job object (debounceId, debounceVia and
 * displayName methods or properties, and the DebounceFor attribute with
 * its maxWait); Hack jobs are named bus commands, so the lock takes this
 * descriptor.
 */
final class DebouncedJob {
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        public string $displayName,
        public string $debounceId = '',
        public ?int $debounceFor = null,
        public ?int $maxWait = null,
        public ?\Illuminate\Cache\Repository $debounceVia = null,
    ) {}

}
