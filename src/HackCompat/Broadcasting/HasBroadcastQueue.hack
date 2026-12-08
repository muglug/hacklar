namespace HackCompat\Broadcasting;

/**
 * The queue connection and queue a broadcast is pushed to. Laravel reads
 * broadcastQueue() or the event's broadcastQueue, queue and connection
 * properties; Hack reads this interface.
 */
interface HasBroadcastQueue {
    public function broadcastQueue(): ?string;

    public function broadcastQueueConnection(): ?string;
}
