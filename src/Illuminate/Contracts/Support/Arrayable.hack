namespace Illuminate\Contracts\Support;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve Laravel's public array conversion contract. */
interface Arrayable<+TKey as arraykey, +TValue> {
    public function toArray(): dict<TKey, TValue>;
}
