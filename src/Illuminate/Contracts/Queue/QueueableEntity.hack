namespace Illuminate\Contracts\Queue;

// An entity a queued job stores by identifier and restores when it runs.
/* HAKANA_IGNORE[UnusedInterface] Laravel API. */
interface QueueableEntity {
    // Get the queueable identity for the entity.
    public function getQueueableId(): mixed;

    // Get the relationships for the entity.
    public function getQueueableRelations(): vec<string>;

    // Get the connection of the entity.
    public function getQueueableConnection(): ?string;
}
