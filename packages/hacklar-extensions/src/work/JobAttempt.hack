namespace Hacklar;

use namespace HH\Lib\{C, Math, Vec};
use type Illuminate\Queue\WorkerOptions;
type JobOptions = shape(
    ?'tries' => int,
    ?'backoff' => vec<int>,
    ?'timeout_ms' => int,
    ?'retry_for' => int,
    ?'max_errors' => int,
    ?'fail_when_missing_models' => bool,
    ?'fail_on_timeout' => bool,
    ?'queue' => string,
);

type JobFailedHandler = (function(
    \Hacklar\JobAttempt,
    string,
    \Throwable,
): Awaitable<void>);
type ManagedJobHandler = (function(
    \Hacklar\JobAttempt,
    string,
): Awaitable<void>);
type JobAttemptMiddleware = (function(
    \Hacklar\JobAttempt,
    string,
    \Hacklar\ManagedJobHandler,
): Awaitable<void>);
type TypedJobHandler<T> = (function(\Hacklar\JobAttempt, T): Awaitable<void>);
type TypedJobFailed<T> = (function(
    \Hacklar\JobAttempt,
    T,
    \Throwable,
): Awaitable<void>);
type TypedJobMiddleware<T> = (function(
    \Hacklar\JobAttempt,
    T,
    \Hacklar\TypedJobHandler<T>,
): Awaitable<void>);

enum JobAttemptStatus: string {
    SUCCEEDED = 'succeeded';
    RELEASED = 'released';
    DELETED = 'deleted';
    FAILED = 'failed';
}

type JobAttemptResult = shape(
    'status' => \Hacklar\JobAttemptStatus,
    ?'delay' => int,
    ?'failure' => \Throwable,
);
type BatchChanges = shape(
    'entries' => vec<\Hacklar\GroupEntry>,
    'steps' => vec<\Hacklar\GroupStep>,
    'cancel' => bool,
);
type ChainChanges = shape(
    'prepend' => vec<\Hacklar\GroupStep>,
    'append' => vec<\Hacklar\GroupStep>,
);

final class FailJob extends \RuntimeException {}
final class DeleteJob extends \Exception {}
final class JobTimeout extends \RuntimeException {}
final class JobAttemptsExhausted extends \RuntimeException {}

final class JobAttempt {
    private ?int $deadline = null;
    private vec<\Hacklar\GroupStep> $batchSteps = vec[];
    private bool $batchCancelled = false;
    private vec<\Hacklar\GroupStep> $chainPrepend = vec[];
    private vec<\Hacklar\GroupStep> $chainAppend = vec[];

    public function __construct(
        public string $id,
        public string $name,
        public string $queue,
        public int $number,
        public string $connection = 'database',
        public ?\Hacklar\Transaction $transaction = null,
        private ?string $batch = null,
        private ?string $chain = null,
        private bool $standalone = false,
    ) {}

    public function batchId(): ?string {
        return $this->batch;
    }

    public function chainId(): ?string {
        return $this->chain;
    }

    public function prependToChain(vec<\Hacklar\GroupStep> $steps): void {
        $this->requireChainSupport();
        $this->chainPrepend = Vec\concat($steps, $this->chainPrepend);
    }

    public function appendToChain(vec<\Hacklar\GroupStep> $steps): void {
        $this->requireChainSupport();
        $this->chainAppend = Vec\concat($this->chainAppend, $steps);
    }

    private function requireChainSupport(): void {
        invariant(
            $this->standalone ||
                $this->chain is nonnull ||
                $this->batch is nonnull,
            'The attempt cannot continue a chain',
        );
    }

    public function chainChanges(): \Hacklar\ChainChanges {
        return shape(
            'prepend' => $this->chainPrepend,
            'append' => $this->chainAppend,
        );
    }

    public function standaloneSteps(): vec<\Hacklar\GroupStep> {
        return $this->standalone
            ? Vec\concat($this->chainPrepend, $this->chainAppend)
            : vec[];
    }

    public function addToBatch(vec<\Hacklar\GroupEntry> $entries): void {
        $this->addStepsToBatch(
            Vec\map($entries, $entry ==> shape('job' => $entry)),
        );
    }

    public function addStepsToBatch(vec<\Hacklar\GroupStep> $steps): void {
        invariant($this->batchId() is nonnull, 'The job has no batch');
        $this->batchSteps = Vec\concat($this->batchSteps, $steps);
    }

    public function cancelBatch(): void {
        invariant($this->batchId() is nonnull, 'The job has no batch');
        $this->batchCancelled = true;
    }

    public function batchChanges(): \Hacklar\BatchChanges {
        $entries = vec[];
        foreach ($this->batchSteps as $step) {
            $entry = $step['job'] ?? null;
            if ($entry is nonnull) $entries[] = $entry;
        }
        return shape(
            'entries' => $entries,
            'steps' => $this->batchSteps,
            'cancel' => $this->batchCancelled,
        );
    }

    public function begin(int $timeoutMs): void {
        if ($timeoutMs === 0) {
            $this->deadline = null;
            return;
        }
        $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
        invariant(
            $timeoutMs > 0 &&
                $timeoutMs <= Math\int_div(\PHP_INT_MAX - $now, 1000000),
            'Invalid job timeout',
        );
        $this->deadline = $now + $timeoutMs * 1000000;
    }

    public function check(): void {
        $deadline = $this->deadline;
        if (
            $deadline is nonnull &&
            \clock_gettime_ns(\CLOCK_MONOTONIC) >= $deadline
        )
            throw new \Hacklar\JobTimeout('Job deadline exceeded');
    }

    public async function pause(int $milliseconds): Awaitable<void> {
        invariant(
            $milliseconds >= 0 &&
                $milliseconds <= Math\int_div(\PHP_INT_MAX, 1000),
            'Invalid job sleep',
        );
        $this->check();
        $micros = $milliseconds * 1000;
        $deadline = $this->deadline;
        if ($deadline is nonnull) {
            $nanoseconds = $deadline - \clock_gettime_ns(\CLOCK_MONOTONIC);
            $remaining = (int)Math\ceil($nanoseconds / 1000.0);
            $micros = Math\maxva(0, Math\minva($micros, $remaining));
        }
        await \HH\Asio\usleep($micros);
        $this->check();
    }
}

abstract final class JobLocks {
    public static function withoutOverlapping(
        \Hacklar\LockBackend $backend,
        (function(string): string) $key,
        int $expires,
        ?int $releaseAfter = null,
    ): \Hacklar\JobAttemptMiddleware {
        invariant(
            $expires > 0 && ($releaseAfter is null || $releaseAfter >= 0),
            'Invalid overlap lock duration',
        );
        return async (
            \Hacklar\JobAttempt $attempt,
            string $payload,
            \Hacklar\ManagedJobHandler $next,
        ) ==> {
            $lock = new \Illuminate\Cache\Lock(
                $backend,
                'job:'.$key($payload),
                $expires,
            );
            if (!await $lock->acquire()) $lock = null;
            if ($lock is null) {
                if ($releaseAfter is null) throw new \Hacklar\DeleteJob();
                throw new \Hacklar\ReleaseJob($releaseAfter);
            }
            try {
                await $next($attempt, $payload);
            } finally {
                await $lock->release();
            }
        };
    }
}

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
