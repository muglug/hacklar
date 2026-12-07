namespace Laravel\Workflow;

final class RetryAfter extends \RuntimeException {
    public function __construct(public int $seconds, string $reason) {
        invariant($seconds >= 0, 'Invalid retry delay');
        parent::__construct($reason);
    }
}
