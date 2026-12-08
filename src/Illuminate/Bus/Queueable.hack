namespace Illuminate\Bus;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Container\Container;

/**
 * Laravel's Queueable trait: a job's connection, queue, delay and chain.
 * Hack jobs are bus commands (Hacklar\QueuedCommand: a registered job
 * name and its payload) or chained batches; both use this trait. Laravel
 * serializes each chained job with PHP's serialize(); here a chained job
 * is a QueuedCommand serialized as JSON (QueuedCommand::serialize), so
 * assertHasChain compares job names where Laravel compares class names.
 * Chain catch callbacks are the names of callbacks registered with
 * HackCompat\Bus\BatchCallbacks::registerChainCatch, where Laravel keeps
 * serialized closures. Connections and queues take strings where Laravel
 * also takes enums. The deduplicator is a closure that is called when the
 * job is queued (its result travels as the job's deduplication ID), since
 * Hack closures cannot be serialized. through() takes middleware objects
 * that implement HackCompat\Queue\QueueableMiddleware, carried in the
 * queued payload and rebuilt by HackCompat\Queue\QueuedMiddleware; they run
 * inside the middleware the job was registered with, as Laravel runs the
 * $middleware property after the job's middleware() method.
 */
trait Queueable {
    // The name of the connection the job should be sent to.
    public ?string $connection = null;

    // The name of the queue the job should be sent to.
    public ?string $queue = null;

    // The job "group" the job should be sent to.
    public ?string $messageGroup = null;

    // The job deduplicator callback the job should use to generate the
    // deduplication ID (only some queues, such as SQS FIFO, use it). It
    // receives the job's payload and queue.
    public ?(function(string, ?string): string) $deduplicator = null;

    // The lock owner token for debounce supersession checks.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public string $debounceOwner = '';

    // The owner of the unique job lock.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public string $uniqueLockOwner = '';

    // The number of seconds before the job should be made available.
    public ?int $delay = null;

    // Indicates whether the job should be dispatched after all database transactions have committed.
    public ?bool $afterCommit = null;

    // The middleware the job should be dispatched through.
    public vec<\HackCompat\Queue\JobMiddleware> $middleware = vec[];

    // The jobs that should run if this job is successful.
    public vec<string> $chained = vec[];

    // The name of the connection the chain should be sent to.
    public ?string $chainConnection = null;

    // The name of the queue the chain should be sent to.
    public ?string $chainQueue = null;

    // The callbacks to be executed on chain failure.
    public ?vec<string> $chainCatchCallbacks = null;

    // Set the desired connection for the job.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function onConnection(?string $connection): this {
        $this->connection = $connection;
        return $this;
    }

    // Set the desired queue for the job.
    public function onQueue(?string $queue): this {
        $this->queue = $queue;
        return $this;
    }

    // Set the desired job "group" (only some queues, such as SQS, support it).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function onGroup(string $group): this {
        $this->messageGroup = $group;
        return $this;
    }

    // Set the desired job deduplicator callback (only some queues, such as
    // SQS FIFO, support it).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withDeduplicator(
        ?(function(string, ?string): string) $deduplicator,
    ): this {
        $this->deduplicator = $deduplicator;
        return $this;
    }

    // Set the desired connection for the chain.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function allOnConnection(?string $connection): this {
        $this->chainConnection = $connection;
        $this->connection = $connection;
        return $this;
    }

    // Set the desired queue for the chain.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function allOnQueue(?string $queue): this {
        $this->chainQueue = $queue;
        $this->queue = $queue;
        return $this;
    }

    // Set the desired delay in seconds for the job.
    public function delay(?int $delay): this {
        $this->delay = $delay;
        return $this;
    }

    // Set the delay for the job to zero seconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withoutDelay(): this {
        $this->delay = 0;
        return $this;
    }

    // Indicate that the job should be dispatched after all database transactions have committed.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function afterCommit(): this {
        $this->afterCommit = true;
        return $this;
    }

    // Indicate that the job should not wait until database transactions have been committed before dispatching.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function beforeCommit(): this {
        $this->afterCommit = false;
        return $this;
    }

    // Specify the middleware the job should be dispatched through.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function through(\HackCompat\Queue\ThroughMiddleware $middleware): this {
        $this->middleware =
            \HackCompat\Queue\QueuedMiddleware::wrap($middleware);
        return $this;
    }

    // Set the jobs that should run if this job is successful.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function chain(vec<Chainable> $chain): this {
        $this->chained = Vec\map(
            ChainedBatch::prepareNestedChain($chain),
            $job ==> $this->serializeJob($job),
        );
        return $this;
    }

    // Prepend a job to the current chain so that it is run after the currently running job.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function prependToChain(Chainable $job): this {
        $this->chained = Vec\concat(
            vec[$this->serializeJob(ChainedBatch::prepareNestedJob($job))],
            $this->chained,
        );
        return $this;
    }

    // Append a job to the end of the current chain.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function appendToChain(Chainable $job): this {
        $this->chained[] =
            $this->serializeJob(ChainedBatch::prepareNestedJob($job));
        return $this;
    }

    // Hack-only: copy the job's through() middleware, message group and
    // deduplicator onto the bus command that queues it.
    protected function withJobOptions(
        \Hacklar\QueuedCommand $command,
    ): \Hacklar\QueuedCommand {
        $command->middleware = $this->middleware;
        $command->messageGroup = $this->messageGroup;
        $command->deduplicator = $this->deduplicator;
        return $command;
    }

    // Serialize a job for queuing.
    protected function serializeJob(Chainable $job): string {
        return ChainedBatch::queuedCommand($job)->serialize();
    }

    /**
     * Dispatch the next job on the chain. Laravel dispatches through the
     * global bus; here the dispatcher may be given, and defaults to the
     * container's.
     */
    public async function dispatchNextJobInChain(
        ?\Illuminate\Contracts\Bus\Dispatcher $bus = null,
    ): Awaitable<void> {
        if (C\is_empty($this->chained)) return;
        $next = \Hacklar\QueuedCommand::unserialize(C\firstx($this->chained));
        $this->chained = Vec\drop($this->chained, 1);
        $next->chained = $this->chained;

        $next->onConnection($next->connection ?? $this->chainConnection);
        $next->onQueue($next->queue ?? $this->chainQueue);

        $next->chainConnection = $this->chainConnection;
        $next->chainQueue = $this->chainQueue;
        $next->chainCatchCallbacks = $this->chainCatchCallbacks;

        $bus ??= Container::getInstance()
            ->get<\Illuminate\Contracts\Bus\Dispatcher>();
        await $bus->dispatch<mixed>($next);
    }

    // Invoke all of the chain's failed job callbacks.
    public async function invokeChainCatchCallbacks(
        \Throwable $e,
    ): Awaitable<void> {
        foreach ($this->chainCatchCallbacks ?? vec[] as $callback) {
            $handler = \HackCompat\Bus\BatchCallbacks::chainCatch($callback);
            await $handler($e);
        }
    }

    // Assert that the job has the given chain of jobs (by job name) attached to it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertHasChain(vec<string> $expectedChain): void {
        invariant(
            !C\is_empty($expectedChain),
            'The expected chain can not be empty.',
        );
        $chain = Vec\map(
            $this->chained,
            $job ==> \Hacklar\QueuedCommand::unserialize($job)->entry['name'],
        );
        invariant(
            $expectedChain === $chain,
            'The job does not have the expected chain: %s',
            Str\join($chain, ', '),
        );
    }

    // Assert that the job has no remaining chained jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertDoesntHaveChain(): void {
        invariant(C\is_empty($this->chained), 'The job has chained jobs.');
    }
}
