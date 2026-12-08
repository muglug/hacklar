namespace Illuminate\Contracts\Database\Eloquent;

// Laravel's ComparesCastableAttributes: whether two cast values are equal,
// for dirty checking.
/* HAKANA_IGNORE[UnusedInterface] Laravel contract. */
interface ComparesCastableAttributes<TValue> {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compare(TValue $firstValue, TValue $secondValue): bool;
}
