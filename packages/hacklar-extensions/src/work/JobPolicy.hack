namespace Hacklar;

use namespace HH\Lib\{C, Math};
use type Illuminate\Queue\WorkerOptions;

final class JobPolicy {
    public int $tries;
    public ?int $timeoutMs;
    public ?int $retryFor;
    public ?int $maxErrors;
    public bool $failWhenMissingModels;
    public bool $failOnTimeout;
    public ?string $queue;
    private vec<int> $backoff;

    public function __construct(
        \Hacklar\JobOptions $options,
        ?WorkerOptions $worker = null,
    ) {
        $this->tries = $options['tries'] ?? $worker?->maxTries ?? 3;
        $timeout = $worker?->timeout;
        $this->timeoutMs = $options['timeout_ms'] ??
            ($timeout is null ? null : $timeout * 1000);
        $this->retryFor = $options['retry_for'] ?? null;
        $this->maxErrors = $options['max_errors'] ?? null;
        $this->failWhenMissingModels =
            $options['fail_when_missing_models'] ?? true;
        $this->failOnTimeout = $options['fail_on_timeout'] ?? false;
        $this->queue = $options['queue'] ?? null;
        if ($this->queue is nonnull)
            \Hacklar\JobQueue::validateQueue($this->queue);
        $backoff = $options['backoff'] ?? vec[];
        $this->backoff =
            $backoff === vec[] ? ($worker?->backoff ?? vec[]) : $backoff;
        invariant(
            $this->tries >= 0 &&
                ($this->timeoutMs is null || $this->timeoutMs >= 0) &&
                (
                    $this->retryFor is null ||
                    ($this->retryFor > 0 && $this->retryFor <= 2147483647)
                ) &&
                ($this->maxErrors is null || $this->maxErrors > 0),
            'Invalid job policy',
        );
        foreach ($this->backoff as $seconds)
            invariant(
                $seconds >= 0 && $seconds <= 2147483647,
                'Invalid backoff delay',
            );
    }

    // The backoff delays, in seconds, for each retry.
    public function backoffDelays(): vec<int> {
        return $this->backoff;
    }

    public function delay(int $attempt, int $default): int {
        if ($this->backoff === vec[]) return $default;
        return
            $this->backoff[Math\minva($attempt, C\count($this->backoff)) - 1];
    }

    public function allows(int $nextAttempt, int $queuedAt, int $at): bool {
        $window = $this->retryFor;
        return $window is null
            ? $this->tries === 0 || $nextAttempt <= $this->tries
            : $at - $queuedAt < $window;
    }
}
