namespace Hacklar\Contracts\Database\Eloquent;

use type Hacklar\Scalar;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications supply their own value casts. */
interface CastsAttributes<TStored as Scalar, TValue as nonnull> {
    public function get(TStored $value): TValue;
    public function set(TValue $value)[]: TStored;
}
