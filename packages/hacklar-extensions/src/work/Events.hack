namespace Hacklar;
type QueuedListenerOptions<T> = shape(
    ?'when' => (function(T): bool),
    ?'debounce' => (function(T): string),
    ?'max_wait' => int,
    ?'middleware' => vec<\Hacklar\JobMiddleware>,
);
