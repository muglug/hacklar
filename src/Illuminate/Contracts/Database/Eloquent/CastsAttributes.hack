namespace Illuminate\Contracts\Database\Eloquent;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications supply their own value casts. */
interface CastsAttributes<TStored, TValue as nonnull> {
    public function get(TStored $value): TValue;
    public function set(TValue $value)[]: TStored;
}
