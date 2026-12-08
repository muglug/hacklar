namespace HackCompat\View;

/**
 * The state of a loop in ManagesLoops: Laravel's $loop variable, which
 * Laravel keeps as an array and hands out as a stdClass. The parent is a
 * snapshot of the enclosing loop when this one started, as Laravel's is.
 */
final class LoopState {
    public function __construct(
        public int $iteration,
        public int $index,
        public ?int $remaining,
        public ?int $count,
        public bool $first,
        public ?bool $last,
        public bool $odd,
        public bool $even,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel's $loop field. */
        public int $depth,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel's $loop field. */
        public ?LoopState $parent,
    ) {}
}
