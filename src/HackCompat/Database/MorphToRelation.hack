namespace HackCompat\Database;

// What whereMorphedTo and whereHasMorph read from a MorphTo relation: its
// columns, each type's owner key, and the morph type and key that point at
// a target.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Erases MorphTo's query generics, which builder methods cannot bind for any relation as Laravel's whereMorphedTo accepts. */
interface MorphToRelation<-TTarget> {
    public function getMorphType(): string;
    public function getForeignKeyName(): string;
    public function getMorphOwnerKey(string $type): string;
    public function morphKeysFor(?TTarget $model): (?string, ?arraykey);
    // Each listed type's unconstrained query, or every declared type's.
    public function morphTypeQueries(
        ?vec<string> $types = null,
    ): vec<MorphTypeQuery>;
}
