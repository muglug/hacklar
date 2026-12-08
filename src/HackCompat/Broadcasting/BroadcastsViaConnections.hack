namespace HackCompat\Broadcasting;

/**
 * The broadcaster connections an event is broadcast on, which Laravel
 * reads with method_exists($event, 'broadcastConnections').
 * Illuminate\Broadcasting\InteractsWithBroadcasting implements it.
 */
interface BroadcastsViaConnections {
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function broadcastVia(?string $connection = null): this;

    public function broadcastConnections(): vec<?string>;
}
