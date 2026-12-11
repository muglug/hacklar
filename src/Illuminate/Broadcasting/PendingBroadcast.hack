namespace Illuminate\Broadcasting;

use type Illuminate\Contracts\Broadcasting\ShouldBroadcast;

/**
 * Laravel's pending broadcast. Laravel dispatches the event when the object
 * is destroyed; Hack has no destructor that can await, so call dispatch(),
 * optionally with the transaction the broadcast should wait for.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] FakePendingBroadcast extends it, as upstream. */
class PendingBroadcast {
    // Create a new pending broadcast instance.
    public function __construct(
        protected \Illuminate\Events\Dispatcher<ShouldBroadcast> $events,
        protected ShouldBroadcast $event,
    ) {}

    // Broadcast the event using a specific broadcaster.
    public function via(?string $connection = null): this {
        $event = $this->event;
        if ($event is \HackCompat\Broadcasting\BroadcastsViaConnections)
            $event->broadcastVia($connection);
        return $this;
    }

    // Broadcast the event to everyone except the current user.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function toOthers(?\Illuminate\Http\Request $request = null): this {
        $event = $this->event;
        if ($event is \HackCompat\Broadcasting\BroadcastsToOthers)
            $event->dontBroadcastToCurrentUser($request);
        return $this;
    }

    // Hack-only: dispatch the event, as Laravel's destructor does.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function dispatch(
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void> {
        await $this->events->dispatch($this->event, $transaction);
    }
}
