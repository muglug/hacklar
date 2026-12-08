namespace Illuminate\Contracts\Database\Eloquent;

// Laravel's DeviatesCastableAttributes: how a cast value is incremented
// or decremented.
/* HAKANA_IGNORE[UnusedInterface] Laravel contract. */
interface DeviatesCastableAttributes<TValue> {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function increment(TValue $value, num $amount): TValue;
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function decrement(TValue $value, num $amount): TValue;
}
