namespace Illuminate\Bus;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Bus\Events\{BatchCanceled, BatchFinished, BatchStarted};
use type Illuminate\Container\Container;

// The events a batch dispatches.
case type BatchEvent = Events\BatchDispatched
    | BatchStarted
    | BatchFinished
    | BatchCanceled;

/**
 * Laravel's job batch. Storage is asynchronous, so the methods that read or
 * write the repository return awaitables. The queue factory is the bus
 * dispatcher's queue resolver, which opens a job queue for a connection
 * and queue name. Dates are DateTimeImmutable where Laravel uses
 * CarbonImmutable.
 *
 * Laravel stores serialized closures in the options; here the then, catch,
 * finally, progress, failure and before options hold names of callbacks
 * registered with HackCompat\Bus\BatchCallbacks, and each is looked up
 * when the batch reaches its state. Batch events go through the
 * container-bound HackCompat\Bus\BatchEvents, as Laravel's go through the
 * bound event dispatcher. A callback that throws is logged through the
 * container's logger, where Laravel reports it. Laravel's __get access to
 * options is not ported: read $options.
 */
<<__Sealed(\Illuminate\Support\Testing\Fakes\BatchFake::class)>>
class Batch
    implements
        \Illuminate\Contracts\Support\Arrayable<string, mixed>,
        \JsonSerializable {
    // Create a new batch instance.
    public function __construct(
        protected QueueResolver $queue,
        protected BatchRepository $repository,
        public string $id,
        public string $name,
        public int $totalJobs,
        public int $pendingJobs,
        public int $failedJobs,
        public vec<string> $failedJobIds,
        public dict<string, mixed> $options,
        public \DateTimeImmutable $createdAt,
        public ?\DateTimeImmutable $cancelledAt = null,
        public ?\DateTimeImmutable $finishedAt = null,
    ) {}

    // Get a fresh instance of the batch represented by this ID.
    public function fresh(): Awaitable<?Batch> {
        return $this->repository->find($this->id);
    }

    // Add additional jobs to the batch.
    public async function add(vec<BatchJob> $jobs): Awaitable<?Batch> {
        $count = 0;
        $queue = self::stringOption($this->options, 'queue');
        $connection = self::stringOption($this->options, 'connection');
        $commands = vec[];
        foreach ($jobs as $job) {
            if ($job is vec<_>) {
                $count += C\count($job);
                $chain = $this->prepareBatchedChain($job);
                $first = C\firstx($chain);
                if ($queue is nonnull) $first->allOnQueue($queue);
                if ($connection is nonnull)
                    $first->allOnConnection($connection);
                $first->chain(Vec\drop($chain, 1));
                $commands[] = $first;
            } else {
                $command = ChainedBatch::queuedCommand($job);
                $command->withBatchId($this->id);
                $count++;
                $commands[] = $command;
            }
        }

        await $this->repository->transaction(async () ==> {
            await $this->repository->incrementTotalJobs($this->id, $count);
            $resolve = $this->queue;
            await $resolve($connection, $queue)->bulk(
                Vec\map($commands, $command ==> $command->toQueueEntry()),
            );
        });

        return await $this->fresh();
    }

    // Prepare a chain that exists within the jobs being added.
    protected function prepareBatchedChain(
        vec<Chainable> $chain,
    ): vec<\Hacklar\QueuedCommand> {
        return Vec\map($chain, $job ==> {
            $command = ChainedBatch::queuedCommand($job);
            $command->withBatchId($this->id);
            return $command;
        });
    }

    // Get the total number of jobs that have been processed by the batch thus far.
    public function processedJobs(): int {
        return $this->totalJobs - $this->pendingJobs;
    }

    // Get the percentage of jobs that have been processed (between 0-100).
    public function progress(): int {
        return $this->totalJobs > 0
            ? (int)Math\round(($this->processedJobs() / $this->totalJobs) * 100)
            : 0;
    }

    // Record that a job within the batch finished successfully, executing any callbacks if necessary.
    public async function recordSuccessfulJob(string $jobId): Awaitable<void> {
        $counts = await $this->decrementPendingJobs($jobId);

        if ($this->isFirstJobProcessed($counts))
            await self::dispatchEvent(new BatchStarted($this));

        if ($this->hasProgressCallbacks())
            await $this->invokeCallbacks('progress');

        if ($counts->pendingJobs === 0) {
            await $this->repository->markAsFinished($this->id);
            if (self::events() is nonnull)
                await self::dispatchEvent(
                    new BatchFinished((await $this->fresh()) ?? $this),
                );
        }

        if ($counts->pendingJobs === 0 && $this->hasThenCallbacks())
            await $this->invokeCallbacks('then');

        if (
            $counts->allJobsHaveRanExactlyOnce() && $this->hasFinallyCallbacks()
        )
            await $this->invokeCallbacks('finally');
    }

    // Decrement the pending jobs for the batch.
    public function decrementPendingJobs(
        string $jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        return $this->repository->decrementPendingJobs($this->id, $jobId);
    }

    // Invoke the callbacks of the given type.
    protected async function invokeCallbacks(
        string $type,
        ?\Throwable $e = null,
    ): Awaitable<void> {
        $batch = (await $this->fresh()) ?? $this;
        foreach (self::callbackNames($this->options, $type) as $handler)
            await $this->invokeHandlerCallback($handler, $batch, $e);
    }

    // Determine if the batch has finished executing.
    public function finished(): bool {
        return $this->finishedAt is nonnull;
    }

    // Determine if the batch has "progress" callbacks.
    public function hasProgressCallbacks(): bool {
        return self::hasOption($this->options, 'progress');
    }

    // Determine if the batch has "success" callbacks.
    public function hasThenCallbacks(): bool {
        return self::hasOption($this->options, 'then');
    }

    // Determine if the batch allows jobs to fail without cancelling the batch.
    public function allowsFailures(): bool {
        return ($this->options['allowFailures'] ?? false) === true;
    }

    // Determine if the batch has job failures.
    public function hasFailures(): bool {
        return $this->failedJobs > 0;
    }

    // Record that a job within the batch failed to finish successfully, executing any callbacks if necessary.
    public async function recordFailedJob(
        string $jobId,
        \Throwable $e,
    ): Awaitable<void> {
        $counts = await $this->incrementFailedJobs($jobId);

        if ($this->isFirstJobProcessed($counts))
            await self::dispatchEvent(new BatchStarted($this));

        if ($counts->failedJobs === 1 && !$this->allowsFailures())
            await $this->cancel($e);

        if ($this->allowsFailures()) {
            if ($this->hasProgressCallbacks())
                await $this->invokeCallbacks('progress', $e);

            if ($this->hasFailureCallbacks())
                await $this->invokeCallbacks('failure', $e);
        }

        if ($counts->failedJobs === 1 && $this->hasCatchCallbacks())
            await $this->invokeCallbacks('catch', $e);

        if (
            $counts->allJobsHaveRanExactlyOnce() && $this->hasFinallyCallbacks()
        )
            await $this->invokeCallbacks('finally');
    }

    // Increment the failed jobs for the batch.
    public function incrementFailedJobs(
        string $jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        return $this->repository->incrementFailedJobs($this->id, $jobId);
    }

    // Determine if this is the first job processed in the batch.
    protected function isFirstJobProcessed(
        UpdatedBatchJobCounts $counts,
    ): bool {
        return
            $this->totalJobs - $counts->pendingJobs + $counts->failedJobs === 1;
    }

    // Determine if the batch has "catch" callbacks.
    public function hasCatchCallbacks(): bool {
        return self::hasOption($this->options, 'catch');
    }

    // Determine if the batch has "failure" callbacks.
    public function hasFailureCallbacks(): bool {
        return self::hasOption($this->options, 'failure');
    }

    // Determine if the batch has "finally" callbacks.
    public function hasFinallyCallbacks(): bool {
        return self::hasOption($this->options, 'finally');
    }

    // Cancel the batch.
    public async function cancel(
        ?\Throwable $exception = null,
    ): Awaitable<void> {
        await $this->repository->cancel($this->id);

        if (self::events() is nonnull)
            await self::dispatchEvent(
                new BatchCanceled((await $this->fresh()) ?? $this, $exception),
            );
    }

    // Determine if the batch has been cancelled.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function canceled(): bool {
        return $this->cancelled();
    }

    // Determine if the batch has been cancelled.
    public function cancelled(): bool {
        return $this->cancelledAt is nonnull;
    }

    // Delete the batch from storage.
    public function delete(): Awaitable<void> {
        return $this->repository->delete($this->id);
    }

    // Invoke a batch callback handler.
    protected async function invokeHandlerCallback(
        string $handler,
        Batch $batch,
        ?\Throwable $e = null,
    ): Awaitable<void> {
        try {
            $callback = \HackCompat\Bus\BatchCallbacks::get($handler);
            await $callback($batch, $e);
        } catch (\Throwable $error) {
            self::report($error);
        }
    }

    // Convert the batch to an array.
    public function toArray(): dict<string, mixed> {
        return dict[
            'id' => $this->id,
            'name' => $this->name,
            'totalJobs' => $this->totalJobs,
            'pendingJobs' => $this->pendingJobs,
            'processedJobs' => $this->processedJobs(),
            'progress' => $this->progress(),
            'failedJobs' => $this->failedJobs,
            'options' => $this->options,
            'createdAt' => self::formatDate($this->createdAt),
            'cancelledAt' => self::formatDate($this->cancelledAt),
            'finishedAt' => self::formatDate($this->finishedAt),
        ];
    }

    // Get the JSON serializable representation of the object.
    public function jsonSerialize(): dict<string, mixed> {
        return $this->toArray();
    }

    // Hack-only: the named callbacks of a type in batch options.
    public static function callbackNames(
        dict<string, mixed> $options,
        string $type,
    ): vec<string> {
        $callbacks = $options[$type] ?? null;
        if (!($callbacks is Traversable<_>)) return vec[];
        $names = vec[];
        foreach ($callbacks as $callback)
            if ($callback is string) $names[] = $callback;
        return $names;
    }

    // Hack-only: a string option, if set.
    public static function stringOption(
        dict<string, mixed> $options,
        string $key,
    ): ?string {
        $value = $options[$key] ?? null;
        return $value is string ? $value : null;
    }

    private static function hasOption(
        dict<string, mixed> $options,
        string $type,
    ): bool {
        $value = $options[$type] ?? null;
        return $value is \HH\Container<_> && !C\is_empty($value);
    }

    // Carbon serializes dates as ISO-8601 UTC strings with microseconds.
    private static function formatDate(?\DateTimeImmutable $date): ?string {
        if ($date is null) return null;
        return $date->setTimezone(new \DateTimeZone('UTC'))
            ->format('Y-m-d\TH:i:s.u\Z') as string;
    }

    private static function events(
    ): ?\Illuminate\Events\Dispatcher<BatchEvent> {
        return \HackCompat\Bus\BatchEvents::resolve(Container::getInstance());
    }

    private static async function dispatchEvent(
        BatchEvent $event,
    ): Awaitable<void> {
        $events = self::events();
        if ($events is nonnull) await $events->dispatch($event);
    }

    private static function report(\Throwable $error): void {
        $container = Container::getInstance();
        if ($container->bound<\Illuminate\Log\Logger>())
            $container->get<\Illuminate\Log\Logger>()
                ->log(
                    \Hacklar\LogLevel::ERROR,
                    'Batch callback failed',
                    dict[
                        'exception' => \get_class($error),
                        'message' => $error->getMessage(),
                    ],
                );
        else
            \error_log(Str\format(
                'Batch callback failed: %s: %s',
                \get_class($error),
                $error->getMessage(),
            ));
    }
}
