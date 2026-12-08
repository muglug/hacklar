namespace HackCompat\Broadcasting;

// Laravel's optional shouldBroadcastNow(): whether the event skips the queue.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's method_exists probe; events implement it. */
interface ShouldBroadcastNowWhen {
    public function shouldBroadcastNow(): bool;
}
