namespace Illuminate\Bus;

// Laravel's prunable batch repository contract.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel batch repository contract. */
interface PrunableBatchRepository extends BatchRepository {
    // Prune all of the entries older than the given date.
    public function prune(\DateTimeInterface $before): Awaitable<int>;
}
