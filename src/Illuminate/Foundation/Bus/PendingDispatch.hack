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
 * Unique and debounced jobs take their locks where they are registered
 * (HackCompat\Bus\UniqueJob and DebouncedJob), so the lock steps of
 * Laravel's destructor are not repeated here; the deduplicator takes no
 * closure, as in the Queueable trait. Dispatching goes through the Bus
 * facade, so Bus::fake() records it.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's pending dispatch is extensible. */
class PendingDispatch {
    use \Illuminate\Support\Traits\Conditionable;

    // Indicates if the job should be dispatched immediately after sending the response.
    protected bool $afterResponse = false;

    // Create a new pending job dispatch.
    public function __construct(protected \Hacklar\QueuedCommand $job) {}

    // Set the desired connection for the job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function onConnection(?string $connection): this {
        $this->job->onConnection($connection);
        return $this;
    }

    // Set the desired queue for the job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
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

    // Set the desired connection for the chain.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function allOnConnection(?string $connection): this {
        $this->job->allOnConnection($connection);
        return $this;
    }

    // Set the desired queue for the chain.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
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
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutDelay(): this {
        $this->job->withoutDelay();
        return $this;
    }

    // Indicate that the job should be dispatched after all database transactions have committed.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function afterCommit(): this {
        $this->job->afterCommit();
        return $this;
    }

    // Indicate that the job should not wait until database transactions have been committed before dispatching.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function beforeCommit(): this {
        $this->job->beforeCommit();
        return $this;
    }

    // Set the jobs that should run if this job is successful.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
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

    // Send the job, as Laravel's destructor does: after the response when
    // requested, else to its queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function dispatch(): Awaitable<DispatchResult<mixed>> {
        if ($this->afterResponse) {
            await Bus::dispatchAfterResponse<mixed>($this->job);
            return shape();
        }
        return await Bus::dispatch<mixed>($this->job);
    }
}
