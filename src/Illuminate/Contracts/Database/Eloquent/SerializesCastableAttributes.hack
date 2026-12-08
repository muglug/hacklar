namespace Illuminate\Contracts\Database\Eloquent;

// Laravel's SerializesCastableAttributes: the form a cast value takes in
// the model's array and JSON output.
/* HAKANA_IGNORE[UnusedInterface] Laravel contract. */
interface SerializesCastableAttributes<TValue> {
    public function serialize(TValue $value): mixed;
}
