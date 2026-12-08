namespace Illuminate\Contracts\Queue;

// Resolves a queued entity from its type and identifier.
/* HAKANA_IGNORE[UnusedInterface] Laravel API. */
interface EntityResolver {
    // Resolve the entity for the given ID.
    public function resolve(string $type, arraykey $id): Awaitable<mixed>;
}
