namespace Illuminate\Contracts\Database\Eloquent;

// Laravel's CastsInboundAttributes: a cast that only transforms values
// written to the model. Laravel passes the model, key and attributes; the
// typed cast takes the value alone, as CastsAttributes does.
/* HAKANA_IGNORE[UnusedInterface] Laravel contract. */
interface CastsInboundAttributes<TStored, TValue> {
    public function set(TValue $value): TStored;
}
