namespace Illuminate\Contracts\Queue;

// An entity a queued job stores by identifier and restores when it runs.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract, implemented by Model. */
interface QueueableEntity {
    // Get the queueable identity for the entity.
    public function getQueueableId(): mixed;

    // Get the relationships for the entity.
    public function getQueueableRelations(): vec<string>;

    // Get the connection of the entity.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getQueueableConnection(): ?string;
}
