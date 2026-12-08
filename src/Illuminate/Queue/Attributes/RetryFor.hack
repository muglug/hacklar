namespace Illuminate\Queue\Attributes;

// How long, from when it was queued, a job class's job may be retried.
final class RetryFor implements \HH\ClassAttribute {
    // The retry window in seconds.
    public int $retryFor;

    public function __construct(
        int $seconds = 0,
        int $minutes = 0,
        int $hours = 0,
    )[write_props] {
        $this->retryFor = $seconds + $minutes * 60 + $hours * 3600;
    }
}
