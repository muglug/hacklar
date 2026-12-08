namespace Hacklar;

use namespace HH\Lib\Math;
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

type JobAttemptResult = shape(
    'status' => \Hacklar\JobAttemptStatus,
    ?'delay' => int,
    ?'failure' => \Throwable,
);

/**
 * One attempt at a queued job. The bus command it runs carries Laravel's
 * Queueable chain and Batchable batch ID, so a job reads its batch and
 * changes its chain here, as a Laravel job does through its own traits.
 */
final class JobAttempt {
    private ?int $deadline = null;

    public function __construct(
        public string $id,
        public string $name,
        public string $queue,
        public int $number,
        public string $connection = 'database',
        public ?\Hacklar\Transaction $transaction = null,
        private ?\Hacklar\QueuedCommand $command = null,
    ) {}

    // The bus command this attempt runs.
    public function command(): ?\Hacklar\QueuedCommand {
        return $this->command;
    }

    // The ID of the batch the job belongs to.
    public function batchId(): ?string {
        return $this->command?->batchId;
    }

    // The batch the job belongs to, as Laravel's Batchable::batch().
    public async function batch(): Awaitable<?\Illuminate\Bus\Batch> {
        $command = $this->command;
        if ($command is null) return null;
        return await $command->batch();
    }

    // Prepend a job to the chain, as Laravel's Queueable::prependToChain().
    public function prependToChain(\Illuminate\Bus\Chainable $job): void {
        $this->requireCommand()->prependToChain($job);
    }

    // Append a job to the chain, as Laravel's Queueable::appendToChain().
    public function appendToChain(\Illuminate\Bus\Chainable $job): void {
        $this->requireCommand()->appendToChain($job);
    }

    private function requireCommand(): \Hacklar\QueuedCommand {
        $command = $this->command;
        invariant($command is nonnull, 'The attempt has no bus command');
        return $command;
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
