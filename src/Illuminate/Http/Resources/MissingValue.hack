namespace Illuminate\Http\Resources;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's MissingValue can be extended. */
class MissingValue implements PotentiallyMissing {
    // Determine if the object should be considered "missing".
    public function isMissing(): bool {
        return true;
    }
}
