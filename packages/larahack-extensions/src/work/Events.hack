namespace Lara;
type QueuedListenerOptions<T> = shape(
    ?'when' => (function(T): bool),
    ?'debounce' => (function(T): string),
    ?'max_wait' => int,
    ?'middleware' => vec<\Lara\JobMiddleware>,
);
