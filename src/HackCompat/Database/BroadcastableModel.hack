namespace HackCompat\Database;

use type Illuminate\Broadcasting\{Channel, PendingBroadcast};

/**
 * A model using Illuminate\Database\Eloquent\BroadcastsEvents. Laravel's
 * BroadcastableModelEventOccurred calls the model's broadcastOn() and
 * looks for broadcastAs() and broadcastWith() with method_exists, and
 * reads broadcastConnection, broadcastQueue and broadcastAfterCommit as
 * properties or methods; Hack declares them here, with the trait giving
 * the defaults.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's method_exists probes on broadcasting models. */
interface BroadcastableModel
    extends
        EloquentModel,
        \Illuminate\Contracts\Broadcasting\HasBroadcastChannel {
    public function broadcastCreated(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast;
    public function broadcastUpdated(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast;
    public function broadcastTrashed(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast;
    public function broadcastRestored(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast;
    public function broadcastDeleted(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast;
    public function broadcastOn(string $event): vec<Channel>;
    public function broadcastAs(string $event): ?string;
    public function broadcastWith(string $event): ?dict<string, mixed>;
    public function broadcastConnection(): ?string;
    public function broadcastQueue(): ?string;
    public function broadcastAfterCommit(): bool;
}
