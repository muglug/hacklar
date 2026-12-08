namespace Illuminate\Queue\Attributes;

// The debounce window of a job class, and its longest wait, in seconds.
final class DebounceFor implements \HH\ClassAttribute {
    public function __construct(
        public int $debounceFor,
        public ?int $maxWait = null,
    )[] {}
}
