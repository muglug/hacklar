namespace Illuminate\Contracts\Queue;

use type Illuminate\Queue\Events\{
    JobFailed,
    Looping,
    WorkerStarting,
    WorkerStopping,
};

// Laravel's queue monitor: listeners for the worker lifecycle events.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface Monitor {
    // Register a callback to be executed on every iteration through the queue loop.
    public function looping(
        (function(Looping): Awaitable<void>) $callback,
    ): void;

    // Register a callback to be executed when a job fails after the maximum number of retries.
    public function failing(
        (function(JobFailed): Awaitable<void>) $callback,
    ): void;

    // Register a callback to be executed when a worker starts.
    public function starting(
        (function(WorkerStarting): Awaitable<void>) $callback,
    ): void;

    // Register a callback to be executed when a daemon queue is stopping.
    public function stopping(
        (function(WorkerStopping): Awaitable<void>) $callback,
    ): void;
}
