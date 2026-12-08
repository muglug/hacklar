namespace Illuminate\Contracts\Events;

use type Illuminate\Events\EventCallback;

/**
 * Laravel's Illuminate\Contracts\Events\Dispatcher. A dispatcher is typed
 * to its event, so the event-name arguments of Laravel's listen(),
 * hasListeners(), flush() and forget() are dropped; dispatch() and until()
 * take the optional transaction the event was raised in, and
 * Laravel's $payload and $halt arguments are dropped (until() is the
 * halting form).
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract for application implementations. */
interface Dispatcher<T> {
    // Register event listeners with the dispatcher.
    public function listen(EventCallback<T> ...$listeners): void;

    // Determine if a given event has listeners.
    public function hasListeners(): bool;

    // Register an event subscriber with the dispatcher.
    public function subscribe(
        (function(
            \Illuminate\Events\Dispatcher<T>,
        ): vec<EventCallback<T>>) $subscriber,
    ): void;

    // Dispatch an event until the first non-null response is returned.
    public function until(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<mixed>;

    // Dispatch an event and call the listeners.
    public function dispatch(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<?vec<mixed>>;

    // Register an event to be dispatched later by flush().
    public function push(T $event): void;

    // Flush the pushed events.
    public function flush(): Awaitable<void>;

    // Remove the listeners from the dispatcher.
    public function forget(): void;

    // Forget all of the queued listeners.
    public function forgetPushed(): void;
}
