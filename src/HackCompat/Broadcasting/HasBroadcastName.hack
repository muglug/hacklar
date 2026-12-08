namespace HackCompat\Broadcasting;

// Laravel's optional broadcastAs(): the name a broadcast event is sent as,
// in place of its class name.
interface HasBroadcastName {
    public function broadcastAs(): string;
}
