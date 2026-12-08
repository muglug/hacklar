namespace Illuminate\Contracts\Broadcasting;

/**
 * Laravel's broadcasting factory. Laravel's event dispatcher also calls
 * queue() on the factory it resolves, which PHP allows without the
 * contract declaring it; Hack declares queue() here, with the transaction
 * the event was dispatched in, so the broadcast waits for it to commit.
 */
interface Factory {
    // Get a broadcaster implementation by name.
    public function connection(?string $name = null): Broadcaster;

    // Queue the given event for broadcast.
    public function queue(
        ShouldBroadcast $event,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void>;
}
