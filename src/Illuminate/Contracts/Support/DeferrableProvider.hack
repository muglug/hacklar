namespace Illuminate\Contracts\Support;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications implement this typed provider contract. */
interface DeferrableProvider {
    public function provides(): vec<class<nonnull>>;
}
