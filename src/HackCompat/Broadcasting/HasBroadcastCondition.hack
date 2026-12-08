namespace HackCompat\Broadcasting;

// Laravel's optional broadcastWhen(): whether a dispatched event is broadcast.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's method_exists probe; events implement it. */
interface HasBroadcastCondition {
    public function broadcastWhen(): bool;
}
