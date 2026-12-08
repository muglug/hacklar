namespace Illuminate\Broadcasting;

// Laravel's InteractsWithBroadcasting. Connections are names where Laravel
// also takes enums.
trait InteractsWithBroadcasting
    implements \HackCompat\Broadcasting\BroadcastsViaConnections {
    // The broadcaster connection to use to broadcast the event.
    protected vec<?string> $broadcastConnection = vec[null];

    // Broadcast the event using a specific broadcaster.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function broadcastVia(?string $connection = null): this {
        $this->broadcastConnection = vec[$connection];
        return $this;
    }

    // Hack-only: broadcast the event using several broadcasters, as
    // Laravel's broadcastVia() does with an array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function broadcastViaMany(vec<string> $connections): this {
        $this->broadcastConnection = \HH\Lib\Vec\map($connections, $c ==> $c);
        return $this;
    }

    // Get the broadcaster connections the event should be broadcast on.
    public function broadcastConnections(): vec<?string> {
        return $this->broadcastConnection;
    }
}
