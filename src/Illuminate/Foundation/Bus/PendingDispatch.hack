namespace Illuminate\Foundation\Bus;

use type Illuminate\Bus\Chainable;
use type Illuminate\Contracts\Bus\DispatchResult;
use type Illuminate\Support\Facades\Bus;

/**
 * Laravel's pending dispatch: a queued job whose connection, queue, delay
 * and chain can still be set before it is sent. Laravel dispatches from
 * __destruct and forwards other calls to the job through __call; Hack has
 * no asynchronous destructors and no dynamic dispatch, so the pending
 * dispatch is sent with dispatch(), and the job's own methods are
 * reached through getJob(). Jobs are bus commands (Hacklar\QueuedCommand).
 * Laravel reads ShouldBeUnique, uniqueId/uniqueFor/uniqueVia and the
 * DebounceFor attribute off the job object; a bus command is a name and a
 * payload, so the unique and debounce settings are passed as the
 * HackCompat\Bus\UniqueJob and DebouncedJob descriptors the locks take,
 * and dispatch() runs the destructor's lock steps (shouldDispatch, the
 * unique job context, acquireDebounceLock, the release on failure) for
 * them. Without descriptors the job's registration (JobQueue) keeps its
 * locks. A Dispatchable job that implements PreparesForDispatch is
 * prepared by Dispatchable::dispatch(), which records the result here for
 * shouldDispatch(). The deduplicator is called when the command is queued.
 * Dispatching goes through the Bus facade, so Bus::fake() records it.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's pending dispatch is extensible. */
class PendingDispatch {
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Foundation\Queue\InteractsWithUniqueJobs;

    // False when the job's prepareForDispatch() aborted the dispatch.
    protected bool $preparedForDispatch = true;

    // Record the result of the job's prepareForDispatch().
    public function withPreparedForDispatch(bool $prepared): this {
        $this->preparedForDispatch = $prepared;
        return $this;
    }

    // Indicates if the job should be dispatched immediately after sending the response.
    protected bool $afterResponse = false;

    // Create a new pending job dispatch.
    public function __construct(
        protected \Hacklar\QueuedCommand $job,
        protected ?\HackCompat\Bus\UniqueJob $unique = null,
        protected ?\HackCompat\Bus\DebouncedJob $debounced = null,
    ) {}

    // Set the desired connection for the job.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function onConnection(?string $connection): this {
        $this->job->onConnection($connection);
        return $this;
    }

    // Set the desired queue for the job.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function onQueue(?string $queue): this {
        $this->job->onQueue($queue);
        return $this;
    }

    // Set the desired job "group".
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function onGroup(string $group): this {
        $this->job->onGroup($group);
        return $this;
    }

    // Set the desired job deduplicator callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withDeduplicator(
        ?(function(string, ?string): string) $deduplicator,
    ): this {
        $this->job->withDeduplicator($deduplicator);
        return $this;
    }

    // Set the desired connection for the chain.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function allOnConnection(?string $connection): this {
        $this->job->allOnConnection($connection);
        return $this;
    }

    // Set the desired queue for the chain.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function allOnQueue(?string $queue): this {
        $this->job->allOnQueue($queue);
        return $this;
    }

    // Set the desired delay in seconds for the job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function delay(?int $delay): this {
        $this->job->delay($delay);
        return $this;
    }

    // Set the delay for the job to zero seconds.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withoutDelay(): this {
        $this->job->withoutDelay();
        return $this;
    }

    // Indicate that the job should be dispatched after all database transactions have committed.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function afterCommit(): this {
        $this->job->afterCommit();
        return $this;
    }

    // Indicate that the job should not wait until database transactions have been committed before dispatching.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function beforeCommit(): this {
        $this->job->beforeCommit();
        return $this;
    }

    // Set the jobs that should run if this job is successful.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function chain(vec<Chainable> $chain): this {
        $this->job->chain($chain);
        return $this;
    }

    // Indicate that the job should be dispatched after the response is sent to the browser.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function afterResponse(bool $afterResponse = true): this {
        $this->afterResponse = $afterResponse;
        return $this;
    }

    // Get the underlying job instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getJob(): \Hacklar\QueuedCommand {
        return $this->job;
    }

    // Determine if the job should be dispatched: a unique job only when
    // its lock is acquired, else UniqueJobSkipped is dispatched.
    protected async function shouldDispatch(): Awaitable<bool> {
        if (!$this->preparedForDispatch) return false;
        $unique = $this->unique;
        if ($unique is null) return true;

        $container = \Illuminate\Container\Container::getInstance();
        $lock = new \Illuminate\Bus\UniqueLock(
            $container->get<\Illuminate\Cache\Repository>(),
        );
        if (await $lock->acquire($unique)) {
            $this->job->uniqueLockOwner = $unique->uniqueLockOwner;
            return true;
        }

        await \HackCompat\Queue\UniqueJobEvents::skipped($container, $unique);
        return false;
    }

    // Acquire the debounce lock for the job: the owner goes with the job,
    // and an unset delay becomes the debounce delay (zero once the maximum
    // wait is exceeded).
    protected async function acquireDebounceLock(): Awaitable<void> {
        $debounced = $this->debounced;
        if ($debounced is null || $debounced->debounceFor is null) return;
        $debounceFor = $debounced->debounceFor;

        if ($this->unique is nonnull)
            throw new \LogicException(
                'A debounced job cannot also implement ShouldBeUnique.',
            );

        $lock = new \Illuminate\Bus\DebounceLock(
            \Illuminate\Container\Container::getInstance()
                ->get<\Illuminate\Cache\Repository>(),
        );
        $result = await $lock->acquire($debounced, $debounceFor);

        $this->job->debounceOwner = $result['owner'];

        if ($this->job->delay is null)
            $this->job->delay = $result['maxWaitExceeded'] ? 0 : $debounceFor;
    }

    // Send the job, as Laravel's destructor does: after the response when
    // requested, else to its queue. A unique job whose lock is held is not
    // sent, and its lock is released when sending fails.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function dispatch(): Awaitable<DispatchResult<mixed>> {
        if (!await $this->shouldDispatch()) return shape();

        $unique = $this->unique;
        if ($unique is nonnull)
            $this->addUniqueJobInformationToContext($unique);

        try {
            await $this->acquireDebounceLock();

            if ($this->afterResponse) {
                await Bus::dispatchAfterResponse<mixed>($this->job);
                return shape();
            }
            return await Bus::dispatch<mixed>($this->job);
        } catch (\Throwable $e) {
            if ($unique is nonnull)
                await (
                    new \Illuminate\Bus\UniqueLock(
                        \Illuminate\Container\Container::getInstance()
                            ->get<\Illuminate\Cache\Repository>(),
                    )
                )->release($unique);
            throw $e;
        } finally {
            if ($unique is nonnull)
                $this->removeUniqueJobInformationFromContext($unique);
        }
    }
}
