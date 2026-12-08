namespace Illuminate\Http\Resources;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract for values a resource may omit. */
interface PotentiallyMissing {
    // Determine if the object should be considered "missing".
    public function isMissing(): bool;
}
