namespace Illuminate\Contracts\Queue;

// Resolves a queued entity from its type and identifier.
/* HAKANA_IGNORE[UnusedInterface] Laravel API. */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel API. */
interface EntityResolver {
    // Resolve the entity for the given ID.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolve(string $type, arraykey $id): Awaitable<mixed>;
}
