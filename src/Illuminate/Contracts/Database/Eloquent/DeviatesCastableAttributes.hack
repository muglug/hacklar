namespace Illuminate\Contracts\Database\Eloquent;

// Laravel's DeviatesCastableAttributes: how a cast value is incremented
// or decremented.
/* HAKANA_IGNORE[UnusedInterface] Laravel contract. */
interface DeviatesCastableAttributes<TValue> {
    public function increment(TValue $value, num $amount): TValue;
    public function decrement(TValue $value, num $amount): TValue;
}
