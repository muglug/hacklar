namespace Illuminate\Contracts\Database\Eloquent;

// Laravel's ComparesCastableAttributes: whether two cast values are equal,
// for dirty checking. The values are the caster's own get() results; they
// are mixed, as upstream, since the generic is erased where the model
// checks for the interface.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface ComparesCastableAttributes {
    public function compare(mixed $firstValue, mixed $secondValue): bool;
}
