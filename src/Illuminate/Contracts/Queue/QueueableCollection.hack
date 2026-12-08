namespace Illuminate\Contracts\Queue;

// A collection of entities a queued job stores by identifier.
/* HAKANA_IGNORE[UnusedInterface] Laravel API. */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel API. */
interface QueueableCollection {
    // Get the type of the entities being queued.
    public function getQueueableClass(): ?string;

    // Get the identifiers for all of the entities.
    public function getQueueableIds(): vec<mixed>;

    // Get the relationships of the entities being queued.
    public function getQueueableRelations(): vec<string>;

    // Get the connection of the entities being queued.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getQueueableConnection(): ?string;
}
