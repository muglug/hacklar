namespace Illuminate\Events;

// Laravel's Illuminate\Events\queueable(): create a new queued closure
// event listener. The closure needs a name to register its job under, and
// an encoder and decoder for its event (see QueuedClosure).
function queueable<T>(
    string $name,
    (function(T): Awaitable<void>) $closure,
    (function(T): string) $encode,
    (function(string): T) $decode,
): QueuedClosure<T> {
    return new QueuedClosure($name, $closure, $encode, $decode);
}
