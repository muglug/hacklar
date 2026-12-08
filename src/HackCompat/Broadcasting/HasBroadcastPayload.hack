namespace HackCompat\Broadcasting;

/**
 * Laravel's optional broadcastWith(): the payload a broadcast event is sent
 * with. Without it, or when it returns null, the payload is the event's
 * public properties. A value keyed by a connection name is the payload for
 * that connection.
 */
interface HasBroadcastPayload {
    public function broadcastWith(): ?dict<string, mixed>;
}
