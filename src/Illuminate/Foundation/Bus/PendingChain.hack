namespace Illuminate\Foundation\Bus;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Bus\{Chainable, ChainedBatch, ChainJobs};
use type Illuminate\Contracts\Bus\{DispatchResult, Dispatcher};

/**
 * Laravel's pending chain. Jobs are bus commands or batches (Laravel also
 * takes class names and closures). Catch callbacks are names registered
 * with HackCompat\Bus\BatchCallbacks::registerChainCatch, where Laravel
 * serializes closures. The dispatcher that Dispatcher::chain() created it
 * with dispatches the chain; otherwise the container's does, as Laravel's
 * app() does. dispatchIf/dispatchUnless take a bool.
 */
<<__Sealed(\Illuminate\Support\Testing\Fakes\PendingChainFake::class)>>
class PendingChain {
    use \Illuminate\Support\Traits\Conditionable;

    // The job to be dispatched first.
    public ?\Hacklar\QueuedCommand $job;

    // The jobs to be chained.
    public vec<Chainable> $chain;

    // The name of the connection the chain should be sent to.
    public ?string $connection = null;

    // The name of the queue the chain should be sent to.
    public ?string $queue = null;

    // The number of seconds before the chain should be made available.
    public ?int $delay = null;

    // The callbacks to be executed on failure.
    public vec<string> $catchCallbacks = vec[];

    // Create a new PendingChain instance.
    public function __construct(
        ?Chainable $job,
        vec<Chainable> $chain,
        private ?Dispatcher $bus = null,
    ) {
        $this->job = $job is null ? null : ChainedBatch::prepareNestedJob($job);
        $this->chain = $chain;
    }

    // Set the desired connection for the job.
    public function onConnection(?string $connection): this {
        $this->connection = $connection;
        return $this;
    }

    // Set the desired queue for the job.
    public function onQueue(?string $queue): this {
        $this->queue = $queue;
        return $this;
    }

    // Prepend a job, or a list of jobs, to the chain.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function prepend(ChainJobs $job): this {
        $jobs = ChainedBatch::prepareNestedChain(self::wrap($job));
        if (C\is_empty($jobs)) return $this;

        $current = $this->job;
        if ($current is nonnull)
            $this->chain = Vec\concat(vec[$current], $this->chain);

        $this->job = $jobs[0];
        $this->chain = Vec\concat(Vec\drop($jobs, 1), $this->chain);

        return $this;
    }

    // Append a job, or a list of jobs, to the chain.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function append(ChainJobs $job): this {
        $jobs = ChainedBatch::prepareNestedChain(self::wrap($job));
        if ($this->job is null && !C\is_empty($jobs)) {
            $this->job = $jobs[0];
            $jobs = Vec\drop($jobs, 1);
        }
        $this->chain = Vec\concat($this->chain, $jobs);

        return $this;
    }

    // Laravel's Collection::wrap() for the jobs prepend() and append() take.
    private static function wrap(ChainJobs $job): vec<Chainable> {
        if ($job is vec<_>) return $job;
        return vec[$job];
    }

    // Set the desired delay in seconds for the chain.
    public function delay(?int $delay): this {
        $this->delay = $delay;
        return $this;
    }

    // Add a callback to be executed on job failure.
    public function catch(string $callback): this {
        $this->catchCallbacks[] = $callback;
        return $this;
    }

    // Get the "catch" callbacks that have been registered.
    public function catchCallbacks(): vec<string> {
        return $this->catchCallbacks;
    }

    // Dispatch the job chain.
    public async function dispatch(): Awaitable<DispatchResult<mixed>> {
        $firstJob = $this->job;
        invariant($firstJob is nonnull, 'A chain needs at least one job');

        $connection = $this->connection;
        if ($connection is nonnull && $connection !== '') {
            $firstJob->chainConnection = $connection;
            $firstJob->connection = $firstJob->connection ?? $connection;
        }

        $queue = $this->queue;
        if ($queue is nonnull && $queue !== '') {
            $firstJob->chainQueue = $queue;
            $firstJob->queue = $firstJob->queue ?? $queue;
        }

        $delay = $this->delay;
        if ($delay is nonnull && $delay !== 0)
            $firstJob->delay = $firstJob->delay ?? $delay;

        $firstJob->chain($this->chain);
        $firstJob->chainCatchCallbacks = $this->catchCallbacks();

        $bus = $this->bus ??
            \Illuminate\Container\Container::getInstance()->get<Dispatcher>();
        return
            await $bus->dispatch<mixed>(ChainedBatch::queuedCommand($firstJob));
    }

    // Dispatch the job chain if the given truth test passes.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function dispatchIf(
        bool $boolean,
    ): Awaitable<?DispatchResult<mixed>> {
        if (!$boolean) return null;
        return await $this->dispatch();
    }

    // Dispatch the job chain unless the given truth test passes.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function dispatchUnless(
        bool $boolean,
    ): Awaitable<?DispatchResult<mixed>> {
        if ($boolean) return null;
        return await $this->dispatch();
    }
}
