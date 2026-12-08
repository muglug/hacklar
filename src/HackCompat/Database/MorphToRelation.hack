namespace HackCompat\Database;

// What whereMorphedTo reads from a MorphTo relation: its columns and the
// morph type and key that point at a target.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Erases MorphTo's query generics, which builder methods cannot bind for any relation as Laravel's whereMorphedTo accepts. */
interface MorphToRelation<-TTarget> {
    public function getMorphType(): string;
    public function getForeignKeyName(): string;
    public function morphKeysFor(?TTarget $model): (?string, ?arraykey);
}
