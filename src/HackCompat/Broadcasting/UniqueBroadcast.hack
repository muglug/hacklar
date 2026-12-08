namespace HackCompat\Broadcasting;

/**
 * The unique lock of a ShouldBeUnique broadcast event: Laravel's optional
 * uniqueId(), uniqueFor() and uniqueVia() methods (or properties and the
 * UniqueFor attribute). Events without it lock on their class alone, for no
 * fixed time, in the container's cache.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's method_exists probe; events implement it. */
interface UniqueBroadcast {
    public function uniqueId(): string;

    public function uniqueFor(): int;

    public function uniqueVia(): ?\Illuminate\Cache\Repository;
}
