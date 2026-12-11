namespace Illuminate\Bus;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Bus\Events\BatchDispatched;
use type Illuminate\Contracts\Container\Container;

// A job that may be added to a batch: a job, a nested batch or a chain.
case type BatchJob = \Hacklar\QueuedCommand
    | ChainedBatch
    | PendingBatch
    | vec<Chainable>;

// Laravel's allowFailures() argument: a flag, a callback or callbacks.
case type AllowFailures = bool | string | vec<string>;

/**
 * Laravel's pending batch. Hack jobs are bus commands or chained batches,
 * which all use Batchable, so Laravel's check that each job uses the trait
 * holds by type; of Laravel's falsy jobs only an empty chain can occur, and
 * the constructor drops it. A PendingBatch among the jobs is added as a
 * ChainedBatch.
 * Laravel serializes the closures given to the callback methods; here each
 * callback is the name of one registered with
 * HackCompat\Bus\BatchCallbacks (see Batch), and allowFailures() keeps only
 * names that are registered, as Laravel keeps only callables. dispatch()
 * and dispatchAfterResponse() are asynchronous; dispatchAfterResponse()
 * stores the batch and adds its jobs after the response through the
 * request's after-response callbacks (Hacklar\AfterResponseContext), or at
 * once outside a request. dispatchIf/dispatchUnless take a bool.
 */
<<__Sealed(\Illuminate\Support\Testing\Fakes\PendingBatchFake::class)>>
class PendingBatch {
    use \Illuminate\Support\Traits\Conditionable;

    // The batch name.
    public string $name = '';

    // The jobs that belong to the batch.
    public vec<BatchJob> $jobs;

    // The batch options.
    public dict<string, mixed> $options = dict[];

    // Create a new pending batch instance.
    public function __construct(
        protected Container $container,
        vec<BatchJob> $jobs,
    ) {
        $this->jobs = Vec\filter($jobs, $job ==> !self::isEmptyChain($job));
    }

    // Add jobs to the batch.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function add(vec<BatchJob> $jobs): this {
        foreach ($jobs as $job)
            $this->jobs[] = $job;
        return $this;
    }

    // Laravel's filter() drops falsy jobs; only an empty chain is falsy here.
    private static function isEmptyChain(BatchJob $job): bool {
        return $job is vec<_> && C\is_empty($job);
    }

    // Add a callback to be executed when the batch is stored.
    public function before(string $callback): this {
        $this->registerCallback('before', $callback);
        return $this;
    }

    // Get the "before" callbacks that have been registered with the pending batch.
    public function beforeCallbacks(): vec<string> {
        return Batch::callbackNames($this->options, 'before');
    }

    // Add a callback to be executed after a job in the batch have executed successfully.
    public function progress(string $callback): this {
        $this->registerCallback('progress', $callback);
        return $this;
    }

    // Get the "progress" callbacks that have been registered with the pending batch.
    public function progressCallbacks(): vec<string> {
        return Batch::callbackNames($this->options, 'progress');
    }

    // Add a callback to be executed after all jobs in the batch have executed successfully.
    public function then(string $callback): this {
        $this->registerCallback('then', $callback);
        return $this;
    }

    // Get the "then" callbacks that have been registered with the pending batch.
    public function thenCallbacks(): vec<string> {
        return Batch::callbackNames($this->options, 'then');
    }

    // Add a callback to be executed after the first failing job in the batch.
    public function catch(string $callback): this {
        $this->registerCallback('catch', $callback);
        return $this;
    }

    // Get the "catch" callbacks that have been registered with the pending batch.
    public function catchCallbacks(): vec<string> {
        return Batch::callbackNames($this->options, 'catch');
    }

    // Add a callback to be executed after the batch has finished executing.
    public function finally(string $callback): this {
        $this->registerCallback('finally', $callback);
        return $this;
    }

    // Get the "finally" callbacks that have been registered with the pending batch.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function finallyCallbacks(): vec<string> {
        return Batch::callbackNames($this->options, 'finally');
    }

    /**
     * Indicate that the batch should not be canceled when a job within the
     * batch fails. Optionally, add callbacks to be executed upon each job
     * failure.
     */
    public function allowFailures(AllowFailures $param = true): this {
        if (!($param is bool)) {
            foreach ($param is string ? vec[$param] : $param as $callback) {
                if (\HackCompat\Bus\BatchCallbacks::has($callback))
                    $this->registerCallback('failure', $callback);
            }
        }

        $this->options['allowFailures'] = $param !== false;
        return $this;
    }

    // Determine if the pending batch allows jobs to fail without cancelling the batch.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function allowsFailures(): bool {
        return ($this->options['allowFailures'] ?? false) === true;
    }

    // Get the "failure" callbacks that have been registered with the pending batch.
    public function failureCallbacks(): vec<string> {
        return Batch::callbackNames($this->options, 'failure');
    }

    // Register a callback by name.
    private function registerCallback(string $type, string $callback): void {
        $callbacks = Batch::callbackNames($this->options, $type);
        $callbacks[] = $callback;
        $this->options[$type] = $callbacks;
    }

    // Set the name for the batch.
    public function name(string $name): this {
        $this->name = $name;
        return $this;
    }

    // Specify the queue connection that the batched jobs should run on.
    public function onConnection(string $connection): this {
        $this->options['connection'] = $connection;
        return $this;
    }

    // Get the connection used by the pending batch.
    public function connection(): ?string {
        return Batch::stringOption($this->options, 'connection');
    }

    // Specify the queue that the batched jobs should run on.
    public function onQueue(?string $queue): this {
        $this->options['queue'] = $queue;
        return $this;
    }

    // Get the queue used by the pending batch.
    public function queue(): ?string {
        return Batch::stringOption($this->options, 'queue');
    }

    // Add additional data into the batch's options array (JSON-encodable values).
    public function withOption(string $key, mixed $value): this {
        $this->options[$key] = $value;
        return $this;
    }

    // Dispatch the batch.
    public async function dispatch(): Awaitable<Batch> {
        $repository = $this->container->get<BatchRepository>();

        $batch = null;
        try {
            $batch = await $this->store($repository);

            $batch = await $batch->add($this->jobs);
        } catch (\Throwable $e) {
            if ($batch is nonnull) await $repository->delete($batch->id);

            throw $e;
        }
        invariant($batch is nonnull, 'The batch was deleted while dispatching');

        await $this->dispatchEvent(new BatchDispatched($batch));

        return $batch;
    }

    // Dispatch the batch after the response is sent to the browser.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function dispatchAfterResponse(): Awaitable<Batch> {
        $repository = $this->container->get<BatchRepository>();

        $batch = await $this->store($repository);

        $callbacks = \Hacklar\AfterResponseContext::current()[0] ?? null;
        if ($callbacks is nonnull)
            $callbacks->push(() ==> $this->dispatchExistingBatch($batch));
        else await $this->dispatchExistingBatch($batch);

        return $batch;
    }

    // Dispatch an existing batch.
    protected async function dispatchExistingBatch(
        Batch $batch,
    ): Awaitable<void> {
        try {
            $added = await $batch->add($this->jobs);
        } catch (\Throwable $e) {
            await $batch->delete();

            throw $e;
        }

        await $this->dispatchEvent(new BatchDispatched($added ?? $batch));
    }

    // Dispatch the batch if the given truth test passes.
    public async function dispatchIf(bool $boolean): Awaitable<?Batch> {
        if (!$boolean) return null;
        return await $this->dispatch();
    }

    // Dispatch the batch unless the given truth test passes.
    public async function dispatchUnless(bool $boolean): Awaitable<?Batch> {
        if ($boolean) return null;
        return await $this->dispatch();
    }

    // Store the batch using the given repository.
    protected async function store(
        BatchRepository $repository,
    ): Awaitable<Batch> {
        $batch = await $repository->store($this);

        foreach ($this->beforeCallbacks() as $handler) {
            try {
                $callback = \HackCompat\Bus\BatchCallbacks::get($handler);
                await $callback($batch, null);
            } catch (\Throwable $e) {
                \error_log('Batch before callback failed: '.\get_class($e));
            }
        }

        return $batch;
    }

    private async function dispatchEvent(BatchEvent $event): Awaitable<void> {
        $events = \HackCompat\Bus\BatchEvents::resolve($this->container);
        if ($events is nonnull) await $events->dispatch($event);
    }
}
