namespace HackCompat\Database;

/**
 * A value cast built from two callbacks, for the casts Laravel returns as
 * anonymous CastsAttributes classes from castUsing(vec[]). The stored form is
 * returned from a pure callback, as CastsAttributes::set() requires.
 */
final class ValueCast<TStored, TValue as nonnull>
    implements \Illuminate\Contracts\Database\Eloquent\CastsAttributes<
        TStored,
        TValue,
    > {
    public function __construct(
        private (function(TStored): TValue) $get,
        private (function(TValue)[]: TStored) $set,
    ) {}

    public function get(TStored $value): TValue {
        return ($this->get)($value);
    }

    public function set(TValue $value)[]: TStored {
        return ($this->set)($value);
    }
}
