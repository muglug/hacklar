namespace HackCompat\Database;

// A model that can be restored after a soft delete: the bound that
// SoftDeletes::restoreOrCreate() and createOrRestore() put on the model
// type, which Hack cannot otherwise relate to the trait's TModel.
// Laravel's macros call restore() on whatever model they find.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Bounds the soft-delete model type for restoreOrCreate, which a trait generic cannot express. */
interface Restorable {
    public function restore(): Awaitable<bool>;
}
