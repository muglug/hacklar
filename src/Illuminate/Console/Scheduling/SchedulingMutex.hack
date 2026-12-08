namespace Illuminate\Console\Scheduling;

/**
 * Laravel's single-server mutex: one claim per event for each scheduled
 * minute. Checks go to the cache, so each operation is awaitable.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's single-server mutex contract; applications bind their own. */
interface SchedulingMutex {
    // Attempts to claim the event's run at $time.
    public function create(
        Event $event,
        \DateTimeInterface $time,
    ): Awaitable<bool>;

    // Whether the event's run at $time has been claimed.
    public function exists(
        Event $event,
        \DateTimeInterface $time,
    ): Awaitable<bool>;
}
