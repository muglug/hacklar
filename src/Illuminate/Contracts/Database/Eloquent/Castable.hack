namespace Illuminate\Contracts\Database\Eloquent;

// Laravel's Castable: a value class that names its own cast. The cast is
// typed by the stored and cast values.
/* HAKANA_IGNORE[UnusedInterface] Laravel contract. */
interface Castable<TStored, TValue as nonnull> {
    public static function castUsing(
        vec<string> $arguments,
    ): CastsAttributes<TStored, TValue>;
}
