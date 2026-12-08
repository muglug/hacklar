namespace Illuminate\Console\Scheduling;

/**
 * Laravel's overlap mutex for scheduled events. Checks go to the cache,
 * so each operation is awaitable.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's overlap mutex contract; applications bind their own. */
interface EventMutex {
    // Attempts to obtain the mutex for the event.
    public function create(Event $event): Awaitable<bool>;

    // Whether another process holds the event's mutex.
    public function exists(Event $event): Awaitable<bool>;

    // Clears the event's mutex.
    public function forget(Event $event): Awaitable<void>;
}
