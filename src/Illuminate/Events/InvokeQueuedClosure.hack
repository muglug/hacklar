namespace Illuminate\Events;

/**
 * Laravel's Illuminate\Events\InvokeQueuedClosure: runs a queued closure
 * listener on the worker, and its catch callbacks when the job fails.
 * Laravel unserializes the closure and spreads its saved arguments; here
 * the closure is the one QueuedClosure registered under its job name, and
 * its argument is the decoded event.
 */
final class InvokeQueuedClosure {
    // Handle the event.
    public async function handle<T>(
        (function(T): Awaitable<void>) $closure,
        T $event,
    ): Awaitable<void> {
        await $closure($event);
    }

    // Handle a job failure: each catch callback gets the event and the
    // exception.
    public async function failed<T>(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        (function(T): Awaitable<void>) $closure,
        T $event,
        vec<(function(T, \Throwable): Awaitable<void>)> $catchCallbacks,
        \Throwable $exception,
    ): Awaitable<void> {
        foreach ($catchCallbacks as $callback)
            await $callback($event, $exception);
    }
}
