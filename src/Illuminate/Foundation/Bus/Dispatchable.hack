namespace Illuminate\Foundation\Bus;

use type Illuminate\Bus\Chainable;
use type Illuminate\Support\Facades\Bus;

/**
 * Laravel's Dispatchable trait for jobs. Laravel's static
 * dispatch(...$arguments) builds the job with `new static(...)`; Hack
 * cannot forward typed constructor arguments, so a job is dispatched once
 * built: (new ProcessPodcast($podcast))->dispatch(). Jobs here are sent
 * as bus commands, so the job says how it becomes one
 * (toQueuedCommand()). dispatchIf/dispatchUnless take a bool and return
 * null where Laravel returns an empty Fluent.
 */
trait Dispatchable {
    // The bus command that carries this job.
    abstract public function toQueuedCommand(): \Hacklar\QueuedCommand;

    // Dispatch the job with the given arguments.
    // As in Laravel's PendingDispatch::shouldDispatch(), a job that
    // prepares itself is prepared first and false aborts the dispatch; the
    // job is prepared before it becomes a bus command, so the command
    // carries what the preparation set.
    public function dispatch(): PendingDispatch {
        $prepared = !(
            $this is \Illuminate\Contracts\Queue\PreparesForDispatch
        ) ||
            $this->prepareForDispatch();
        return static::newPendingDispatch($this->toQueuedCommand())
            ->withPreparedForDispatch($prepared);
    }

    // Dispatch the job if the given truth test passes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dispatchIf(bool $boolean): ?PendingDispatch {
        return $boolean ? $this->dispatch() : null;
    }

    // Dispatch the job unless the given truth test passes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dispatchUnless(bool $boolean): ?PendingDispatch {
        return !$boolean ? $this->dispatch() : null;
    }

    // Dispatch the job in the current process; queued jobs run through
    // their queue's sync dispatch.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dispatchSync(): Awaitable<mixed> {
        return Bus::dispatchSync<mixed>($this->toQueuedCommand());
    }

    // Dispatch the job after the response is sent to the browser.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dispatchAfterResponse(): PendingDispatch {
        return $this->dispatch()->afterResponse();
    }

    // Set the jobs that should run if this job is successful.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withChain(vec<Chainable> $chain): PendingChain {
        return new PendingChain($this->toQueuedCommand(), $chain);
    }

    // Create a new pending job dispatch instance.
    protected static function newPendingDispatch(
        \Hacklar\QueuedCommand $job,
    ): PendingDispatch {
        return new PendingDispatch($job);
    }
}
