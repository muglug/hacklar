namespace HackCompat\Broadcasting;

// Laravel's optional broadcastWhen(): whether a dispatched event is broadcast.
interface HasBroadcastCondition {
    public function broadcastWhen(): bool;
}
